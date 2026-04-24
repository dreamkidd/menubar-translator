import XCTest
@testable import MenubarTranslator

final class MockBackendTests: XCTestCase {
    func testIdentifierIsMock() {
        XCTAssertEqual(MockBackend().identifier, "mock:echo")
    }

    func testInferReturnsEchoedUserMessage() async throws {
        let backend = MockBackend()
        let raw = try await backend.infer(
            InferencePrompt(systemMessage: "s", userMessage: "hello", temperature: 0.1, maxOutputTokens: 32)
        )
        XCTAssertEqual(raw.output, "[mock] hello")
        XCTAssertFalse(raw.rawResponse.isEmpty)
    }
}
