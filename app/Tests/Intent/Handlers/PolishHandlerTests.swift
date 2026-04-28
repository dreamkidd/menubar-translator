import XCTest
@testable import MenubarTranslator

final class PolishHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .polish, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try PolishHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "helo wrld"))
        XCTAssertTrue(prompt.userMessage.contains("helo wrld"))
        XCTAssertFalse(prompt.systemMessage.isEmpty)
        XCTAssertEqual(handler.intent, .polish)
    }

    func testPostprocessTrimsWhitespace() throws {
        let handler = try PolishHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertEqual(try handler.postprocess("  hello world  \n", for: makeRequest(text: "x")), "hello world")
    }

    func testPostprocessThrowsOnEmpty() throws {
        let handler = try PolishHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertThrowsError(try handler.postprocess("   ", for: makeRequest(text: "x")))
    }
}
