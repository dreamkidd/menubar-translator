import XCTest
@testable import Nib

private struct StubCoreMLMTModelRunner: CoreMLMTModelRunning {
    let output: String

    func translate(_ request: LocalTranslationRequest, using spec: TranslationModelSpec) async throws -> String {
        output
    }
}

final class CoreMLMTBackendTests: XCTestCase {
    func testDefaultSpecsUseKnownCoreMLPackageLayout() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("TranslationModels", isDirectory: true)
        let specs = CoreMLMTBackend.defaultSpecs(modelRootDirectory: root)

        let englishToChinese = try XCTUnwrap(specs[.englishToChinese])
        XCTAssertEqual(englishToChinese.id, "opus-en-zh-coreml")
        XCTAssertEqual(englishToChinese.encoderModelURL.lastPathComponent, "encoder.mlpackage")
        XCTAssertEqual(englishToChinese.decoderModelURL.lastPathComponent, "decoder.mlpackage")
        XCTAssertEqual(englishToChinese.tokenizerDirectoryURL.lastPathComponent, "tokenizer")
        XCTAssertEqual(englishToChinese.maxInputTokens, 256)
        XCTAssertEqual(englishToChinese.maxOutputTokens, 256)

        let chineseToEnglish = try XCTUnwrap(specs[.chineseToEnglish])
        XCTAssertEqual(chineseToEnglish.id, "opus-mul-en-big-coreml")
        XCTAssertEqual(chineseToEnglish.encoderModelURL.lastPathComponent, "OpusMT_Encoder_128.mlpackage")
        XCTAssertEqual(chineseToEnglish.decoderModelURL.lastPathComponent, "OpusMT_Decoder_128.mlpackage")
        XCTAssertEqual(chineseToEnglish.tokenizerDirectoryURL.lastPathComponent, "tokenizer")
        XCTAssertEqual(chineseToEnglish.maxInputTokens, 128)
        XCTAssertEqual(chineseToEnglish.maxOutputTokens, 128)
        XCTAssertEqual(chineseToEnglish.sourceTextPrefix, ">>zho<< ")
        XCTAssertEqual(chineseToEnglish.decoderStartTokenID, 59_385)
        XCTAssertEqual(chineseToEnglish.eosTokenID, 777)
        XCTAssertEqual(chineseToEnglish.padTokenID, 59_385)
    }

    func testTranslateThrowsModelUnavailableWhenModelFilesAreMissing() async {
        let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let spec = TranslationModelSpec(
            id: "opus-en-zh",
            sourceLanguageCode: "en",
            targetLanguageCode: "zh",
            encoderModelURL: temporaryDirectory.appendingPathComponent("encoder.mlpackage"),
            decoderModelURL: temporaryDirectory.appendingPathComponent("decoder.mlpackage"),
            tokenizerDirectoryURL: temporaryDirectory.appendingPathComponent("tokenizer", isDirectory: true),
            maxInputTokens: 256,
            maxOutputTokens: 256,
            license: "apache-2.0",
            qualityTier: "baseline"
        )
        let backend = CoreMLMTBackend(specs: [.englishToChinese: spec])

        do {
            _ = try await backend.translate(
                LocalTranslationRequest(
                    text: "hello",
                    direction: .englishToChinese,
                    captureSource: .selection,
                    mode: .quick
                )
            )
            XCTFail("expected modelUnavailable")
        } catch let error as LocalTranslationError {
            guard case .modelUnavailable = error else {
                return XCTFail("expected modelUnavailable, got \(error)")
            }
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testTranslateRunsInjectedRunnerWhenModelFilesExist() async throws {
        let fileManager = FileManager.default
        let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(
            at: temporaryDirectory.appendingPathComponent("encoder.mlpackage", isDirectory: true),
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: temporaryDirectory.appendingPathComponent("decoder.mlpackage", isDirectory: true),
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: temporaryDirectory.appendingPathComponent("tokenizer", isDirectory: true),
            withIntermediateDirectories: true
        )

        let spec = TranslationModelSpec(
            id: "opus-en-zh",
            sourceLanguageCode: "en",
            targetLanguageCode: "zh",
            encoderModelURL: temporaryDirectory.appendingPathComponent("encoder.mlpackage"),
            decoderModelURL: temporaryDirectory.appendingPathComponent("decoder.mlpackage"),
            tokenizerDirectoryURL: temporaryDirectory.appendingPathComponent("tokenizer", isDirectory: true),
            maxInputTokens: 256,
            maxOutputTokens: 256,
            license: "apache-2.0",
            qualityTier: "baseline"
        )
        let backend = CoreMLMTBackend(
            specs: [.englishToChinese: spec],
            runner: StubCoreMLMTModelRunner(output: "你好")
        )

        let output = try await backend.translate(
            LocalTranslationRequest(
                text: "hello",
                direction: .englishToChinese,
                captureSource: .selection,
                mode: .quick
            )
        )

        XCTAssertEqual(output.text, "你好")
        XCTAssertEqual(output.rawText, "你好")
    }
}
