import AppKit
import Foundation

struct ClipboardTextSource: SanitizedTextSource {
    func readSanitizedText(maxLength: Int = 1_500) throws -> String {
        let pasteboard = NSPasteboard.general
        guard let rawText = pasteboard.string(forType: .string) else {
            throw IntentError.missingParameters("Clipboard has no text")
        }

        return try TextSanitizer.sanitize(rawText, maxLength: maxLength)
    }
}
