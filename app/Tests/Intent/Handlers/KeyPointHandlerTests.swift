import XCTest
@testable import MenubarTranslator

final class KeyPointHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .keyPoint, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try KeyPointHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "a paragraph"))
        XCTAssertTrue(prompt.userMessage.contains("a paragraph"))
        XCTAssertEqual(handler.intent, .keyPoint)
    }

    func testPostprocessNormalizesBulletMarkers() throws {
        let handler = try KeyPointHandler(library: IntentPromptLibrary.loadBundled())
        let raw = "* first\n* second\n• third"
        let cleaned = try handler.postprocess(raw, for: makeRequest(text: "x"))
        XCTAssertTrue(cleaned.contains("- first"))
        XCTAssertTrue(cleaned.contains("- second"))
        XCTAssertTrue(cleaned.contains("- third"))
    }

    func testPostprocessRejectsEmpty() throws {
        let handler = try KeyPointHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertThrowsError(try handler.postprocess("  \n  ", for: makeRequest(text: "x")))
    }
}
