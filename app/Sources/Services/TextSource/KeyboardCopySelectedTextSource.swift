import AppKit
import CoreGraphics
import Foundation

struct SelectionPasteboardSnapshot {
    let restore: () -> Void
}

protocol SelectionPasteboard: AnyObject {
    var changeCount: Int { get }
    func string() -> String?
    func snapshot() -> SelectionPasteboardSnapshot
}

enum KeyboardCopySelectionError: Error, Equatable, LocalizedError {
    case clipboardDidNotChange
    case clipboardHasNoText

    var errorDescription: String? {
        switch self {
        case .clipboardDidNotChange:
            return "Keyboard copy fallback did not receive selected text."
        case .clipboardHasNoText:
            return "Keyboard copy fallback copied no text."
        }
    }
}

final class GeneralSelectionPasteboard: SelectionPasteboard {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    var changeCount: Int {
        pasteboard.changeCount
    }

    func string() -> String? {
        pasteboard.string(forType: .string)
    }

    func snapshot() -> SelectionPasteboardSnapshot {
        let storedItems = pasteboard.pasteboardItems?.map { item in
            item.types.reduce(into: [NSPasteboard.PasteboardType: Data]()) { result, type in
                result[type] = item.data(forType: type)
            }
        } ?? []

        return SelectionPasteboardSnapshot { [pasteboard] in
            pasteboard.clearContents()

            let restoredItems = storedItems.map { storedItem in
                let item = NSPasteboardItem()
                for (type, data) in storedItem {
                    item.setData(data, forType: type)
                }
                return item
            }

            if !restoredItems.isEmpty {
                pasteboard.writeObjects(restoredItems)
            }
        }
    }
}

struct KeyboardCopySelectedTextSource: SanitizedTextSource {
    let pasteboard: any SelectionPasteboard
    let copySelectionToClipboard: () -> Void
    let waitForClipboardChange: (_ originalChangeCount: Int, _ pasteboard: any SelectionPasteboard) -> Void

    init(
        pasteboard: any SelectionPasteboard = GeneralSelectionPasteboard(),
        copySelectionToClipboard: @escaping () -> Void = KeyboardCopySelectedTextSource.postCommandC,
        waitForClipboardChange: @escaping (_ originalChangeCount: Int, _ pasteboard: any SelectionPasteboard) -> Void = KeyboardCopySelectedTextSource.waitForClipboardChange
    ) {
        self.pasteboard = pasteboard
        self.copySelectionToClipboard = copySelectionToClipboard
        self.waitForClipboardChange = waitForClipboardChange
    }

    func readSanitizedText(maxLength: Int = 1_500) throws -> String {
        let snapshot = pasteboard.snapshot()
        defer { snapshot.restore() }

        let originalChangeCount = pasteboard.changeCount
        copySelectionToClipboard()
        waitForClipboardChange(originalChangeCount, pasteboard)

        guard pasteboard.changeCount != originalChangeCount else {
            throw KeyboardCopySelectionError.clipboardDidNotChange
        }

        guard let rawText = pasteboard.string() else {
            throw KeyboardCopySelectionError.clipboardHasNoText
        }

        return try TextSanitizer.sanitize(rawText, maxLength: maxLength)
    }

    private static func postCommandC() {
        guard
            let source = CGEventSource(stateID: .hidSystemState),
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)
        else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private static func waitForClipboardChange(
        originalChangeCount: Int,
        pasteboard: any SelectionPasteboard
    ) {
        let deadline = Date().addingTimeInterval(0.35)
        while Date() < deadline {
            if pasteboard.changeCount != originalChangeCount {
                return
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
    }
}
