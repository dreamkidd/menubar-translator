import XCTest
@testable import MenubarTranslator

private struct StubHandler: IntentHandler {
    let intent: Intent = .polish

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        InferencePrompt(
            systemMessage: "polish",
            userMessage: request.text,
            temperature: 0.15,
            maxOutputTokens: 256
        )
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class IntentHandlerConformanceTests: XCTestCase {
    func testStubHandlerBuildsPromptFromRequest() throws {
        let handler = StubHandler()
        let req = IntentRequest(
            intent: .polish,
            text: "hi",
            captureSource: .selection,
            deliveryMode: .replaceSelection,
            translateDirection: nil,
            translateMode: nil
        )
        let prompt = try handler.buildPrompt(for: req)
        XCTAssertEqual(prompt.systemMessage, "polish")
        XCTAssertEqual(prompt.userMessage, "hi")
    }

    func testStubHandlerPostprocessTrims() throws {
        let handler = StubHandler()
        let req = IntentRequest(
            intent: .polish,
            text: "hi",
            captureSource: .selection,
            deliveryMode: .replaceSelection,
            translateDirection: nil,
            translateMode: nil
        )
        XCTAssertEqual(try handler.postprocess("  hello  ", for: req), "hello")
    }
}
