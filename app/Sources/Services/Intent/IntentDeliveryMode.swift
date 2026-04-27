import Foundation

enum IntentDeliveryMode: String, Codable, CaseIterable, Sendable {
    case replaceSelection
    case insertAtCursor
    case copyToClipboard
}
