import XCTest
@testable import MenubarTranslator

final class InferenceModelsTests: XCTestCase {
    func testInferencePromptStoresFields() {
        let prompt = InferencePrompt(
            systemMessage: "you translate",
            userMessage: "hello",
            temperature: 0.15,
            maxOutputTokens: 256
        )
        XCTAssertEqual(prompt.systemMessage, "you translate")
        XCTAssertEqual(prompt.userMessage, "hello")
        XCTAssertEqual(prompt.temperature, 0.15)
        XCTAssertEqual(prompt.maxOutputTokens, 256)
    }

    func testInferenceRawResultStoresOutputAndRaw() {
        let r = InferenceRawResult(output: "你好", rawResponse: "{json...}")
        XCTAssertEqual(r.output, "你好")
        XCTAssertEqual(r.rawResponse, "{json...}")
    }

    func testInferenceErrorLocalizedDescriptions() {
        XCTAssertEqual(InferenceError.timeout.errorDescription, "Inference request timed out.")
        XCTAssertEqual(InferenceError.backendUnavailable.errorDescription, "Inference backend is unavailable.")
    }
}
