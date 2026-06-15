import CoreML
import Foundation

protocol CoreMLMTModelRunning: Sendable {
    func translate(_ request: LocalTranslationRequest, using spec: TranslationModelSpec) async throws -> String
}

struct CoreMLMTBackend: LocalTranslationBackend {
    let specs: [LanguageDirection: TranslationModelSpec]
    let runner: any CoreMLMTModelRunning

    init(
        specs: [LanguageDirection: TranslationModelSpec],
        runner: any CoreMLMTModelRunning = CoreMLMTModelRunner()
    ) {
        self.specs = specs
        self.runner = runner
    }

    var identifier: String {
        "coreml-mt"
    }

    func translate(_ request: LocalTranslationRequest) async throws -> LocalTranslationOutput {
        guard let spec = specs[request.direction] else {
            throw LocalTranslationError.unsupportedLanguagePair(
                source: request.direction.sourceLanguageCode,
                target: request.direction.targetLanguageCode
            )
        }

        try ensureModelPackageExists(for: spec)

        let rawOutput = try await runner.translate(request, using: spec)
        let cleaned = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw LocalTranslationError.invalidOutput
        }

        return LocalTranslationOutput(text: cleaned, rawText: rawOutput)
    }

    private func ensureModelPackageExists(for spec: TranslationModelSpec) throws {
        let requiredPaths = [
            spec.encoderModelURL.path,
            spec.decoderModelURL.path,
            spec.tokenizerDirectoryURL.path
        ]

        let missingPath = requiredPaths.first { !FileManager.default.fileExists(atPath: $0) }
        if let missingPath {
            throw LocalTranslationError.modelUnavailable(
                "Core ML translation model package is missing: \(missingPath)"
            )
        }
    }
}

extension CoreMLMTBackend {
    static func defaultSpecs(modelRootDirectory: URL = defaultModelRootDirectory()) -> [LanguageDirection: TranslationModelSpec] {
        [
            .englishToChinese: defaultSpec(
                id: "opus-en-zh-coreml",
                sourceLanguageCode: "en",
                targetLanguageCode: "zh",
                directory: modelRootDirectory.appendingPathComponent("opus-en-zh", isDirectory: true),
                license: "apache-2.0",
                qualityTier: "baseline"
            ),
            .chineseToEnglish: defaultSpec(
                id: "opus-mul-en-big-coreml",
                sourceLanguageCode: "zh",
                targetLanguageCode: "en",
                directory: modelRootDirectory.appendingPathComponent("opus-mul-en", isDirectory: true),
                encoderFilename: "OpusMT_Encoder_128.mlpackage",
                decoderFilename: "OpusMT_Decoder_128.mlpackage",
                maxInputTokens: 128,
                maxOutputTokens: 128,
                license: "apache-2.0",
                qualityTier: "baseline",
                sourceTextPrefix: ">>zho<< "
            )
        ]
    }

    static func defaultModelRootDirectory() -> URL {
        let fileManager = FileManager.default
        if let applicationSupport = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) {
            return applicationSupport
                .appendingPathComponent("Nib", isDirectory: true)
                .appendingPathComponent("TranslationModels", isDirectory: true)
        }

        return fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Nib", isDirectory: true)
            .appendingPathComponent("TranslationModels", isDirectory: true)
    }

    private static func defaultSpec(
        id: String,
        sourceLanguageCode: String,
        targetLanguageCode: String,
        directory: URL,
        encoderFilename: String = "encoder.mlpackage",
        decoderFilename: String = "decoder.mlpackage",
        maxInputTokens: Int = 256,
        maxOutputTokens: Int = 256,
        license: String,
        qualityTier: String,
        sourceTextPrefix: String? = nil
    ) -> TranslationModelSpec {
        TranslationModelSpec(
            id: id,
            sourceLanguageCode: sourceLanguageCode,
            targetLanguageCode: targetLanguageCode,
            encoderModelURL: directory.appendingPathComponent(encoderFilename, isDirectory: true),
            decoderModelURL: directory.appendingPathComponent(decoderFilename, isDirectory: true),
            tokenizerDirectoryURL: directory.appendingPathComponent("tokenizer", isDirectory: true),
            maxInputTokens: maxInputTokens,
            maxOutputTokens: maxOutputTokens,
            license: license,
            qualityTier: qualityTier,
            sourceTextPrefix: sourceTextPrefix
        )
    }
}

struct CoreMLMTModelRunner: CoreMLMTModelRunning {
    private static let modelCache = CoreMLMTModelCache()

    func translate(_ request: LocalTranslationRequest, using spec: TranslationModelSpec) async throws -> String {
        do {
            let tokenizer = try await CoreMLMTTokenizerLoader().load(from: spec.tokenizerDirectoryURL)
            let encoder = try loadModel(contentsOf: spec.encoderModelURL)
            let decoder = try loadModel(contentsOf: spec.decoderModelURL)
            let sourceText = (spec.sourceTextPrefix ?? "") + request.text
            let encoded = tokenizer.encode(text: sourceText, addSpecialTokens: true)
            let inputIDs = Array(encoded.prefix(spec.maxInputTokens))
            let attentionMask = inputIDs.map { _ in 1 }

            let encoderInput = try MLDictionaryFeatureProvider(dictionary: [
                "input_ids": MLFeatureValue(
                    multiArray: try makeInt32Array(
                        values: inputIDs,
                        paddedTo: spec.maxInputTokens,
                        padValue: spec.padTokenID
                    )
                ),
                "attention_mask": MLFeatureValue(
                    multiArray: try makeInt32Array(
                        values: attentionMask,
                        paddedTo: spec.maxInputTokens,
                        padValue: 0
                    )
                )
            ])
            let encoderOutput = try await encoder.prediction(from: encoderInput)
            guard let encoderHiddenStates = encoderOutput.featureValue(for: "output")?.multiArrayValue else {
                throw LocalTranslationError.invalidOutput
            }

            var decoderTokenIDs = [spec.decoderStartTokenID]
            for _ in 0..<spec.maxOutputTokens {
                let decoderInput = try MLDictionaryFeatureProvider(dictionary: [
                    "input_ids": MLFeatureValue(
                        multiArray: try makeInt32Array(
                            values: decoderTokenIDs,
                            paddedTo: spec.maxOutputTokens,
                            padValue: spec.padTokenID
                        )
                    ),
                    "encoder_hidden_states": MLFeatureValue(multiArray: encoderHiddenStates),
                    "encoder_attention_mask": MLFeatureValue(
                        multiArray: try makeInt32Array(
                            values: attentionMask,
                            paddedTo: spec.maxInputTokens,
                            padValue: 0
                        )
                    )
                ])
                let decoderOutput = try await decoder.prediction(from: decoderInput)
                guard let logits = decoderOutput.featureValue(for: "logits")?.multiArrayValue else {
                    throw LocalTranslationError.invalidOutput
                }

                let nextTokenID = try argmaxTokenID(
                    in: logits,
                    atSequenceIndex: max(decoderTokenIDs.count - 1, 0)
                )
                if nextTokenID == spec.eosTokenID {
                    break
                }
                decoderTokenIDs.append(nextTokenID)
            }

            let generated = decoderTokenIDs.dropFirst().filter { $0 != spec.padTokenID }
            return tokenizer.decode(tokenIds: Array(generated), skipSpecialTokens: true)
        } catch let error as LocalTranslationError {
            throw error
        } catch {
            throw LocalTranslationError.failed(error.localizedDescription)
        }
    }

    private func makeInt32Array(
        values: [Int],
        paddedTo length: Int,
        padValue: Int
    ) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: [1, NSNumber(value: length)], dataType: .int32)
        for index in 0..<length {
            let value = index < values.count ? values[index] : padValue
            array[index] = NSNumber(value: Int32(value))
        }
        return array
    }

    private func loadModel(contentsOf url: URL) throws -> MLModel {
        try Self.modelCache.model(for: url)
    }

    private func argmaxTokenID(
        in logits: MLMultiArray,
        atSequenceIndex sequenceIndex: Int
    ) throws -> Int {
        guard logits.shape.count == 3 else {
            throw LocalTranslationError.invalidOutput
        }

        let sequenceLength = logits.shape[1].intValue
        let vocabularySize = logits.shape[2].intValue
        guard sequenceIndex >= 0, sequenceIndex < sequenceLength, vocabularySize > 0 else {
            throw LocalTranslationError.invalidOutput
        }

        let strides = logits.strides.map(\.intValue)
        let sequenceOffset = sequenceIndex * strides[1]
        var bestTokenID = 0
        var bestValue = -Double.greatestFiniteMagnitude

        for tokenID in 0..<vocabularySize {
            let value = logits[sequenceOffset + tokenID * strides[2]].doubleValue
            if value > bestValue {
                bestValue = value
                bestTokenID = tokenID
            }
        }

        return bestTokenID
    }
}

private final class CoreMLMTModelCache: @unchecked Sendable {
    private let lock = NSLock()
    private var loadedModels = [String: MLModel]()

    func model(for url: URL) throws -> MLModel {
        let key = url.resolvingSymlinksInPath().path
        lock.lock()
        if let model = loadedModels[key] {
            lock.unlock()
            return model
        }
        lock.unlock()

        let model = try loadModelFromDisk(url)

        lock.lock()
        loadedModels[key] = model
        lock.unlock()
        return model
    }

    private func loadModelFromDisk(_ url: URL) throws -> MLModel {
        if url.pathExtension == "mlmodelc" {
            return try MLModel(contentsOf: url)
        }

        let compiledURL = compiledModelURL(for: url)
        if FileManager.default.fileExists(atPath: compiledURL.path) {
            return try MLModel(contentsOf: compiledURL)
        }

        let temporaryCompiledURL = try MLModel.compileModel(at: url)
        do {
            try FileManager.default.copyItem(at: temporaryCompiledURL, to: compiledURL)
            return try MLModel(contentsOf: compiledURL)
        } catch {
            return try MLModel(contentsOf: temporaryCompiledURL)
        }
    }

    private func compiledModelURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("mlmodelc")
    }
}
