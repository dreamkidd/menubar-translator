import Foundation

enum LanguageDirection: String, CaseIterable, Identifiable, Codable {
    case englishToChinese
    case chineseToEnglish

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .englishToChinese:
            return "English → Chinese"
        case .chineseToEnglish:
            return "Chinese → English"
        }
    }

    var sourceLanguageCode: String {
        switch self {
        case .englishToChinese:
            return "en"
        case .chineseToEnglish:
            return "zh"
        }
    }

    var targetLanguageCode: String {
        switch self {
        case .englishToChinese:
            return "zh"
        case .chineseToEnglish:
            return "en"
        }
    }
}

enum TranslationMode: String, CaseIterable, Identifiable, Codable {
    case quick
    case assistant

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quick:
            return "Quick"
        case .assistant:
            return "Assistant"
        }
    }
}

struct TranslationOptions: Sendable, Codable {
    let mode: TranslationMode
    let temperature: Double
    let maxOutputTokens: Int
    let allowExplanation: Bool

    static let quickDefault = TranslationOptions(
        mode: .quick,
        temperature: 0.15,
        maxOutputTokens: 256,
        allowExplanation: false
    )

    static let assistantDefault = TranslationOptions(
        mode: .assistant,
        temperature: 0.3,
        maxOutputTokens: 512,
        allowExplanation: true
    )
}

enum TranslationSourceType: String, Codable {
    case manualInput
    case clipboard
    case selectedText
}

struct TranslationRequest: Sendable {
    let text: String
    let direction: LanguageDirection
    let sourceType: TranslationSourceType
    let options: TranslationOptions
}

struct TranslationResult: Sendable {
    let sourceText: String
    let translatedText: String
    let detectedSourceLanguage: String
    let targetLanguage: String
    let sourceType: TranslationSourceType
    let rawOutput: String?
}

enum TranslationError: LocalizedError {
    case emptyInput
    case unavailableTextSource
    case engineUnavailable
    case invalidModelOutput
    case outputPolicyViolation
    case translationFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "No text was provided for translation."
        case .unavailableTextSource:
            return "No usable text was found from the current source."
        case .engineUnavailable:
            return "The translation engine is not ready yet."
        case .invalidModelOutput:
            return "The model output was empty or invalid."
        case .outputPolicyViolation:
            return "The model response contained extra content outside translated text."
        case .translationFailed(let message):
            return message
        }
    }
}
