import XCTest
@testable import MenubarTranslator

private struct StubBackend: InferenceBackend {
    let identifier: String = "stub:v1"
    let outputText: String
    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        InferenceRawResult(output: outputText, rawResponse: "{\"ok\":true}")
    }
}

private struct FailingBackend: InferenceBackend {
    let identifier: String = "stub:fail"
    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        throw InferenceError.backendUnavailable
    }
}

private struct UppercasePolishHandler: IntentHandler {
    let intent: Intent = .polish
    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        InferencePrompt(systemMessage: "polish", userMessage: request.text, temperature: 0.1, maxOutputTokens: 32)
    }
    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        raw.uppercased()
    }
}

final class DefaultIntentEngineTests: XCTestCase {
    func testExecuteRunsHandlerAndBackendAndReturnsPostprocessedOutput() async throws {
        let engine = DefaultIntentEngine(
            backend: StubBackend(outputText: "hello"),
            registry: IntentRegistry(handlers: [UppercasePolishHandler()])
        )
        let req = IntentRequest(
            intent: .polish, text: "raw", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
        let result = try await engine.execute(req)
        XCTAssertEqual(result.output, "HELLO")
        XCTAssertEqual(result.input, "raw")
        XCTAssertEqual(result.intent, .polish)
        XCTAssertEqual(result.backendIdentifier, "stub:v1")
        XCTAssertGreaterThanOrEqual(result.latencyMs, 0)
    }

    func testExecuteThrowsWhenNoHandlerRegistered() async {
        let engine = DefaultIntentEngine(
            backend: StubBackend(outputText: "x"),
            registry: IntentRegistry(handlers: [])
        )
        let req = IntentRequest(
            intent: .translate, text: "x", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
        do {
            _ = try await engine.execute(req)
            XCTFail("expected throw")
        } catch let error as IntentError {
            XCTAssertEqual(error, .noHandlerRegistered(.translate))
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testExecutePropagatesBackendError() async {
        let engine = DefaultIntentEngine(
            backend: FailingBackend(),
            registry: IntentRegistry(handlers: [UppercasePolishHandler()])
        )
        let req = IntentRequest(
            intent: .polish, text: "x", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
        do {
            _ = try await engine.execute(req)
            XCTFail("expected throw")
        } catch let error as InferenceError {
            XCTAssertEqual(error, .backendUnavailable)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testExecuteRejectsEmptyInput() async {
        let engine = DefaultIntentEngine(
            backend: StubBackend(outputText: "x"),
            registry: IntentRegistry(handlers: [UppercasePolishHandler()])
        )
        let req = IntentRequest(
            intent: .polish, text: "   ", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
        do {
            _ = try await engine.execute(req)
            XCTFail("expected throw")
        } catch let error as IntentError {
            XCTAssertEqual(error, .emptyInput)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }
}
