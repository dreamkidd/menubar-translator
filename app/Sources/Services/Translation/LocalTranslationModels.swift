import Foundation

struct LocalTranslationRequest: Sendable {
    let text: String
    let direction: LanguageDirection
    let captureSource: CaptureSource
    let mode: TranslationMode
}

struct LocalTranslationOutput: Sendable, Equatable {
    let text: String
    let rawText: String
}

struct LocalTranslationResult: Sendable, Equatable {
    let input: String
    let output: String
    let direction: LanguageDirection
    let captureSource: CaptureSource
    let backendIdentifier: String
    let latencyMs: Int
}

enum LocalTranslationError: Error, Equatable, LocalizedError {
    case backendUnavailable(String)
    case modelUnavailable(String)
    case unsupportedLanguagePair(source: String, target: String)
    case invalidOutput
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .backendUnavailable(let reason):
            return reason
        case .modelUnavailable(let reason):
            return reason
        case .unsupportedLanguagePair(let source, let target):
            return "No local translation model is available for \(source) to \(target)."
        case .invalidOutput:
            return "The local translation backend returned an empty or invalid result."
        case .failed(let reason):
            return reason
        }
    }
}

protocol LocalTranslationBackend: Sendable {
    var identifier: String { get }
    func translate(_ request: LocalTranslationRequest) async throws -> LocalTranslationOutput
}

struct TranslationModelSpec: Sendable, Equatable {
    let id: String
    let sourceLanguageCode: String
    let targetLanguageCode: String
    let encoderModelURL: URL
    let decoderModelURL: URL
    let tokenizerDirectoryURL: URL
    let maxInputTokens: Int
    let maxOutputTokens: Int
    let license: String
    let qualityTier: String
    let sourceTextPrefix: String?
    let decoderStartTokenID: Int
    let eosTokenID: Int
    let padTokenID: Int

    init(
        id: String,
        sourceLanguageCode: String,
        targetLanguageCode: String,
        encoderModelURL: URL,
        decoderModelURL: URL,
        tokenizerDirectoryURL: URL,
        maxInputTokens: Int,
        maxOutputTokens: Int,
        license: String,
        qualityTier: String,
        sourceTextPrefix: String? = nil,
        decoderStartTokenID: Int = 59_385,
        eosTokenID: Int = 777,
        padTokenID: Int = 59_385
    ) {
        self.id = id
        self.sourceLanguageCode = sourceLanguageCode
        self.targetLanguageCode = targetLanguageCode
        self.encoderModelURL = encoderModelURL
        self.decoderModelURL = decoderModelURL
        self.tokenizerDirectoryURL = tokenizerDirectoryURL
        self.maxInputTokens = maxInputTokens
        self.maxOutputTokens = maxOutputTokens
        self.license = license
        self.qualityTier = qualityTier
        self.sourceTextPrefix = sourceTextPrefix
        self.decoderStartTokenID = decoderStartTokenID
        self.eosTokenID = eosTokenID
        self.padTokenID = padTokenID
    }
}
