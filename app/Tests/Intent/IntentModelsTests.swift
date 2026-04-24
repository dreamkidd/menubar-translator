import XCTest
@testable import MenubarTranslator

final class IntentModelsTests: XCTestCase {
    func testIntentRequestStoresCoreFields() {
        let req = IntentRequest(
            intent: .polish,
            text: "hello world",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: nil,
            translateMode: nil
        )
        XCTAssertEqual(req.intent, .polish)
        XCTAssertEqual(req.text, "hello world")
        XCTAssertEqual(req.captureSource, .clipboard)
        XCTAssertEqual(req.deliveryMode, .copyToClipboard)
    }

    func testIntentRequestCarriesTranslateParametersWhenPresent() {
        let req = IntentRequest(
            intent: .translate,
            text: "你好",
            captureSource: .selection,
            deliveryMode: .replaceSelection,
            translateDirection: .chineseToEnglish,
            translateMode: .quick
        )
        XCTAssertEqual(req.translateDirection, .chineseToEnglish)
        XCTAssertEqual(req.translateMode, .quick)
    }

    func testIntentResultStoresBackendAndLatency() {
        let result = IntentResult(
            intent: .translate,
            input: "hello",
            output: "你好",
            backendIdentifier: "ollama:gemma4:e4b",
            latencyMs: 412
        )
        XCTAssertEqual(result.backendIdentifier, "ollama:gemma4:e4b")
        XCTAssertEqual(result.latencyMs, 412)
    }

    func testIntentErrorLocalizedDescriptions() {
        XCTAssertEqual(IntentError.emptyInput.errorDescription, "No text was provided.")
        XCTAssertEqual(IntentError.timeout.errorDescription, "The request timed out.")
    }
}
