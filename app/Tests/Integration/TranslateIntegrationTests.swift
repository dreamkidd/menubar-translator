import XCTest
@testable import MenubarTranslator

final class TranslateIntegrationTests: XCTestCase {
    func testTranslateEndToEndThroughDefaultEngineWithMockBackend() async throws {
        let engine = DefaultIntentEngine(
            backend: MockBackend(),
            registry: IntentRegistry(handlers: [TranslateHandler()])
        )

        let request = IntentRequest(
            intent: .translate,
            text: "hello world",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: .englishToChinese,
            translateMode: .quick
        )

        let result = try await engine.execute(request)
        XCTAssertEqual(result.intent, .translate)
        XCTAssertEqual(result.input, "hello world")
        XCTAssertFalse(result.output.isEmpty)
        XCTAssertEqual(result.backendIdentifier, "mock:echo")
    }

    func testTranslateRejectsRequestWithoutDirection() async {
        let engine = DefaultIntentEngine(
            backend: MockBackend(),
            registry: IntentRegistry(handlers: [TranslateHandler()])
        )
        let req = IntentRequest(
            intent: .translate,
            text: "hi",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: nil,
            translateMode: .quick
        )
        do {
            _ = try await engine.execute(req)
            XCTFail("expected throw")
        } catch let err as IntentError {
            if case .missingParameters = err { /* ok */ } else {
                XCTFail("expected missingParameters, got \(err)")
            }
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
