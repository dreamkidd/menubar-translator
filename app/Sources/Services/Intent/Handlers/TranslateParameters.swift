import Foundation

enum LanguageDirection: String, CaseIterable, Identifiable, Codable, Sendable {
    case englishToChinese
    case chineseToEnglish

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .englishToChinese: return "English → Chinese"
        case .chineseToEnglish: return "Chinese → English"
        }
    }

    var sourceLanguageCode: String {
        switch self {
        case .englishToChinese: return "en"
        case .chineseToEnglish: return "zh"
        }
    }

    var targetLanguageCode: String {
        switch self {
        case .englishToChinese: return "zh"
        case .chineseToEnglish: return "en"
        }
    }
}

enum TranslationMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case quick
    case assistant

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quick: return "Quick"
        case .assistant: return "Assistant"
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
