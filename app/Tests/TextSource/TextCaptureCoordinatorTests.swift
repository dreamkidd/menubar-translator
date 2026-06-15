import XCTest
@testable import Nib

private struct StubTextSource: SanitizedTextSource {
    let result: Result<String, Error>

    func readSanitizedText(maxLength: Int) throws -> String {
        try result.get()
    }
}

final class TextCaptureCoordinatorTests: XCTestCase {
    func testReadPreferredTextUsesSelectedTextBeforeClipboard() throws {
        let coordinator = TextCaptureCoordinator(
            selectedTextSource: StubTextSource(result: .success("selected text")),
            clipboardTextSource: StubTextSource(result: .success("clipboard text"))
        )

        let captured = try coordinator.readPreferredText()

        XCTAssertEqual(captured.text, "selected text")
        XCTAssertEqual(captured.source, .selection)
    }

    func testReadPreferredTextFallsBackToClipboardWhenSelectionIsUnavailable() throws {
        let coordinator = TextCaptureCoordinator(
            selectedTextSource: StubTextSource(result: .failure(TextSourceError.noSelectedText)),
            clipboardTextSource: StubTextSource(result: .success("clipboard text"))
        )

        let captured = try coordinator.readPreferredText()

        XCTAssertEqual(captured.text, "clipboard text")
        XCTAssertEqual(captured.source, .clipboard)
    }

    func testReadPreferredTextReportsSelectionAndClipboardFailuresWhenBothAreUnavailable() {
        let coordinator = TextCaptureCoordinator(
            selectedTextSource: StubTextSource(result: .failure(TextSourceError.accessibilityPermissionRequired)),
            clipboardTextSource: StubTextSource(result: .failure(IntentError.missingParameters("Clipboard has no text")))
        )

        do {
            _ = try coordinator.readPreferredText()
            XCTFail("expected text capture failure")
        } catch let error as TextCaptureError {
            let message = error.errorDescription ?? ""
            XCTAssertTrue(message.contains("Accessibility permission is required"))
            XCTAssertTrue(message.contains("Clipboard has no text"))
        } catch {
            XCTFail("expected TextCaptureError, got \(error)")
        }
    }
}
