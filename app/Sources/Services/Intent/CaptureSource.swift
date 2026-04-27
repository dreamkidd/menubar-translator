import Foundation

enum CaptureSource: String, Codable, CaseIterable, Sendable {
    case manualInput
    case clipboard
    case selection
}
