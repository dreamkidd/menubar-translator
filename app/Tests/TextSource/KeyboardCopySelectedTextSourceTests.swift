import XCTest
@testable import Nib

private final class FakeSelectionPasteboard: SelectionPasteboard {
    var changeCount: Int
    var text: String?
    private(set) var restoreCount = 0

    init(changeCount: Int = 0, text: String? = nil) {
        self.changeCount = changeCount
        self.text = text
    }

    func string() -> String? {
        text
    }

    func snapshot() -> SelectionPasteboardSnapshot {
        let originalText = text
        let originalChangeCount = changeCount
        return SelectionPasteboardSnapshot { [weak self] in
            self?.text = originalText
            self?.changeCount = originalChangeCount
            self?.restoreCount += 1
        }
    }
}

final class KeyboardCopySelectedTextSourceTests: XCTestCase {
    func testReadSanitizedTextCopiesSelectionThenRestoresPreviousClipboard() throws {
        let pasteboard = FakeSelectionPasteboard(changeCount: 10, text: "previous clipboard")
        let source = KeyboardCopySelectedTextSource(
            pasteboard: pasteboard,
            copySelectionToClipboard: {
                pasteboard.text = "selected text"
                pasteboard.changeCount = 11
            },
            waitForClipboardChange: { _, _ in }
        )

        let text = try source.readSanitizedText(maxLength: 1_500)

        XCTAssertEqual(text, "selected text")
        XCTAssertEqual(pasteboard.text, "previous clipboard")
        XCTAssertEqual(pasteboard.changeCount, 10)
        XCTAssertEqual(pasteboard.restoreCount, 1)
    }

    func testReadSanitizedTextFailsWhenCopyDoesNotChangeClipboard() {
        let pasteboard = FakeSelectionPasteboard(changeCount: 10, text: "previous clipboard")
        let source = KeyboardCopySelectedTextSource(
            pasteboard: pasteboard,
            copySelectionToClipboard: {},
            waitForClipboardChange: { _, _ in }
        )

        do {
            _ = try source.readSanitizedText(maxLength: 1_500)
            XCTFail("expected keyboard copy fallback to fail")
        } catch let error as KeyboardCopySelectionError {
            XCTAssertEqual(error, .clipboardDidNotChange)
            XCTAssertEqual(pasteboard.text, "previous clipboard")
            XCTAssertEqual(pasteboard.restoreCount, 1)
        } catch {
            XCTFail("expected KeyboardCopySelectionError, got \(error)")
        }
    }
}
