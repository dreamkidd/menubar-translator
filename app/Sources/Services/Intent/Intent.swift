import Foundation

enum Intent: String, Codable, CaseIterable, Sendable, Identifiable {
    case translate
    case polish
    case formalize
    case shorter
    case keyPoint
    case long

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .translate: return "Translate"
        case .polish: return "Polish"
        case .formalize: return "Formalize"
        case .shorter: return "Shorter"
        case .keyPoint: return "Key Point"
        case .long: return "Longer"
        }
    }

    var compactDisplayName: String {
        switch self {
        case .translate: return "Tr"
        case .polish: return "Po"
        case .formalize: return "Fo"
        case .shorter: return "Sh"
        case .keyPoint: return "KP"
        case .long: return "Lo"
        }
    }
}
