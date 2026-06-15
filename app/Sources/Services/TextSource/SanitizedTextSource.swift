import Foundation

protocol SanitizedTextSource {
    func readSanitizedText(maxLength: Int) throws -> String
}

enum TextSanitizer {
    static func sanitize(_ rawText: String, maxLength: Int) throws -> String {
        let cleaned = rawText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r\n", with: "\n")

        guard !cleaned.isEmpty else {
            throw IntentError.emptyInput
        }

        guard cleaned.count > maxLength else {
            return cleaned
        }

        return String(cleaned.prefix(maxLength))
    }
}

enum TextSourceError: Error, Equatable, LocalizedError {
    case accessibilityPermissionRequired
    case focusedElementUnavailable
    case noSelectedText

    var errorDescription: String? {
        switch self {
        case .accessibilityPermissionRequired:
            return "Accessibility permission is required to read selected text."
        case .focusedElementUnavailable:
            return "The focused app did not expose a readable text selection."
        case .noSelectedText:
            return "No selected text was found."
        }
    }
}

struct TextCaptureError: Error, LocalizedError {
    let selectedTextError: Error
    let clipboardTextError: Error

    var errorDescription: String? {
        let selectedMessage = Self.describe(selectedTextError)
        let clipboardMessage = Self.describe(clipboardTextError)
        return "Selected text could not be read: \(selectedMessage) Clipboard fallback failed: \(clipboardMessage)"
    }

    private static func describe(_ error: Error) -> String {
        if let localized = (error as? LocalizedError)?.errorDescription, !localized.isEmpty {
            return localized
        }
        return error.localizedDescription
    }
}

struct FallbackTextSourceError: Error, LocalizedError {
    let primaryError: Error
    let fallbackError: Error

    var errorDescription: String? {
        let primaryMessage = Self.describe(primaryError)
        let fallbackMessage = Self.describe(fallbackError)
        return "Primary text reader failed: \(primaryMessage) Fallback text reader failed: \(fallbackMessage)"
    }

    private static func describe(_ error: Error) -> String {
        if let localized = (error as? LocalizedError)?.errorDescription, !localized.isEmpty {
            return localized
        }
        return error.localizedDescription
    }
}

struct FallbackTextSource: SanitizedTextSource {
    let primary: any SanitizedTextSource
    let fallback: any SanitizedTextSource

    func readSanitizedText(maxLength: Int) throws -> String {
        do {
            return try primary.readSanitizedText(maxLength: maxLength)
        } catch {
            let primaryError = error
            do {
                return try fallback.readSanitizedText(maxLength: maxLength)
            } catch {
                throw FallbackTextSourceError(
                    primaryError: primaryError,
                    fallbackError: error
                )
            }
        }
    }
}

struct CapturedText: Equatable {
    let text: String
    let source: CaptureSource
}

struct TextCaptureCoordinator {
    let selectedTextSource: any SanitizedTextSource
    let clipboardTextSource: any SanitizedTextSource

    init(
        selectedTextSource: any SanitizedTextSource = FallbackTextSource(
            primary: AccessibilitySelectedTextSource(),
            fallback: KeyboardCopySelectedTextSource()
        ),
        clipboardTextSource: any SanitizedTextSource = ClipboardTextSource()
    ) {
        self.selectedTextSource = selectedTextSource
        self.clipboardTextSource = clipboardTextSource
    }

    func readPreferredText(maxLength: Int = 1_500) throws -> CapturedText {
        do {
            let selectedText = try selectedTextSource.readSanitizedText(maxLength: maxLength)
            return CapturedText(text: selectedText, source: .selection)
        } catch let selectedTextError {
            do {
                let clipboardText = try clipboardTextSource.readSanitizedText(maxLength: maxLength)
                return CapturedText(text: clipboardText, source: .clipboard)
            } catch {
                throw TextCaptureError(
                    selectedTextError: selectedTextError,
                    clipboardTextError: error
                )
            }
        }
    }
}
