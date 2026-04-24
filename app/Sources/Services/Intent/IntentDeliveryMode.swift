import Foundation

enum IntentDeliveryMode: String, Codable, Sendable {
    case replaceSelection
    case insertAtCursor
    case copyToClipboard
}
