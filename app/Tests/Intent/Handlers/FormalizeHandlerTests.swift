import XCTest
@testable import MenubarTranslator

final class FormalizeHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .formalize, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try FormalizeHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "gonna send this tmrw"))
        XCTAssertTrue(prompt.userMessage.contains("gonna send this tmrw"))
        XCTAssertEqual(handler.intent, .formalize)
    }

    func testPostprocessTrimsAndRejectsEmpty() throws {
        let handler = try FormalizeHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertEqual(try handler.postprocess(" hi ", for: makeRequest(text: "x")), "hi")
        XCTAssertThrowsError(try handler.postprocess("   ", for: makeRequest(text: "x")))
    }
}
