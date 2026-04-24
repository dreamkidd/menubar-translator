import XCTest
@testable import MenubarTranslator

private struct TaggedHandler: IntentHandler {
    let intent: Intent
    let tag: String

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        InferencePrompt(systemMessage: tag, userMessage: request.text, temperature: 0.1, maxOutputTokens: 16)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        raw
    }
}

final class IntentRegistryTests: XCTestCase {
    func testReturnsHandlerForRegisteredIntent() throws {
        let registry = IntentRegistry(handlers: [
            TaggedHandler(intent: .polish, tag: "polish-tag"),
            TaggedHandler(intent: .translate, tag: "translate-tag")
        ])
        let handler = try XCTUnwrap(registry.handler(for: .polish))
        let prompt = try handler.buildPrompt(for: IntentRequest(
            intent: .polish, text: "x", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        ))
        XCTAssertEqual(prompt.systemMessage, "polish-tag")
    }

    func testReturnsNilForUnregisteredIntent() {
        let registry = IntentRegistry(handlers: [TaggedHandler(intent: .polish, tag: "x")])
        XCTAssertNil(registry.handler(for: .translate))
    }

    func testLastRegistrationWinsOnCollision() throws {
        let registry = IntentRegistry(handlers: [
            TaggedHandler(intent: .polish, tag: "first"),
            TaggedHandler(intent: .polish, tag: "second")
        ])
        let handler = try XCTUnwrap(registry.handler(for: .polish))
        let prompt = try handler.buildPrompt(for: IntentRequest(
            intent: .polish, text: "x", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        ))
        XCTAssertEqual(prompt.systemMessage, "second")
    }
}
