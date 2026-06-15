import ApplicationServices
import Foundation

struct AccessibilityPermissionDiagnostic: Equatable {
    let bundleIdentifier: String
    let bundlePath: String

    static func current(bundle: Bundle = .main) -> AccessibilityPermissionDiagnostic {
        AccessibilityPermissionDiagnostic(
            bundleIdentifier: bundle.bundleIdentifier ?? "unknown",
            bundlePath: bundle.bundleURL.path
        )
    }
}

struct AccessibilityPermissionRequiredError: Error, Equatable, LocalizedError {
    let diagnostic: AccessibilityPermissionDiagnostic

    var errorDescription: String? {
        "Accessibility permission is required to read selected text. macOS still reports this running app as untrusted: bundle id \(diagnostic.bundleIdentifier), path \(diagnostic.bundlePath). Quit and relaunch Nib. If it still fails, remove and re-add this exact app in System Settings > Privacy & Security > Accessibility."
    }
}

struct AccessibilitySelectedTextSource: SanitizedTextSource {
    func readSanitizedText(maxLength: Int = 1_500) throws -> String {
        let isTrusted = AXIsProcessTrustedWithOptions([
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary)
        guard isTrusted else {
            throw AccessibilityPermissionRequiredError(diagnostic: .current())
        }

        let systemElement = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        let focusedError = AXUIElementCopyAttributeValue(
            systemElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        )
        guard focusedError == .success, let focusedValue else {
            throw TextSourceError.focusedElementUnavailable
        }

        let focusedElement = focusedValue as! AXUIElement
        var selectedValue: CFTypeRef?
        let selectedError = AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSelectedTextAttribute as CFString,
            &selectedValue
        )
        guard selectedError == .success, let selectedText = selectedValue as? String else {
            throw TextSourceError.noSelectedText
        }

        return try TextSanitizer.sanitize(selectedText, maxLength: maxLength)
    }
}
