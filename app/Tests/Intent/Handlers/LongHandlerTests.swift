import XCTest
@testable import MenubarTranslator

final class LongHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .long, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try LongHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "brief note"))
        XCTAssertTrue(prompt.userMessage.contains("brief note"))
        XCTAssertEqual(handler.intent, .long)
    }

    func testPostprocessTrimsAndRejectsEmpty() throws {
        let handler = try LongHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertEqual(try handler.postprocess(" hi ", for: makeRequest(text: "x")), "hi")
        XCTAssertThrowsError(try handler.postprocess("   ", for: makeRequest(text: "x")))
    }
}
