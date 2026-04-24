import Foundation

enum CaptureSource: String, Codable, Sendable {
    case manualInput
    case clipboard
    case selection
}
