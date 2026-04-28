import XCTest
@testable import MenubarTranslator

final class ShorterHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .shorter, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try ShorterHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "a long piece of text here"))
        XCTAssertTrue(prompt.userMessage.contains("a long piece of text here"))
        XCTAssertEqual(handler.intent, .shorter)
    }

    func testPostprocessTrimsAndRejectsEmpty() throws {
        let handler = try ShorterHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertEqual(try handler.postprocess(" ok ", for: makeRequest(text: "x")), "ok")
        XCTAssertThrowsError(try handler.postprocess("   ", for: makeRequest(text: "x")))
    }
}
