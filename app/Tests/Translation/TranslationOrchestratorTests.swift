import XCTest
@testable import Nib

private struct StubLocalTranslationBackend: LocalTranslationBackend {
    let identifier: String
    let result: Result<LocalTranslationOutput, Error>

    func translate(_ request: LocalTranslationRequest) async throws -> LocalTranslationOutput {
        try result.get()
    }
}

final class TranslationOrchestratorTests: XCTestCase {
    func testTranslateUsesPrimaryLocalTranslationBackend() async throws {
        let backend = StubLocalTranslationBackend(
            identifier: "local:coreml",
            result: .success(LocalTranslationOutput(text: "你好，世界", rawText: "你好，世界"))
        )
        let orchestrator = TranslationOrchestrator(primaryBackend: backend)

        let result = try await orchestrator.translate(
            LocalTranslationRequest(
                text: "hello world",
                direction: .englishToChinese,
                captureSource: .selection,
                mode: .quick
            )
        )

        XCTAssertEqual(result.output, "你好，世界")
        XCTAssertEqual(result.input, "hello world")
        XCTAssertEqual(result.captureSource, .selection)
        XCTAssertEqual(result.backendIdentifier, "local:coreml")
        XCTAssertGreaterThanOrEqual(result.latencyMs, 0)
    }

    func testTranslateFallsBackWhenPrimaryModelIsUnavailable() async throws {
        let primary = StubLocalTranslationBackend(
            identifier: "local:coreml",
            result: .failure(LocalTranslationError.modelUnavailable("missing model package"))
        )
        let fallback = StubLocalTranslationBackend(
            identifier: "local:fallback",
            result: .success(LocalTranslationOutput(text: "fallback output", rawText: "fallback output"))
        )
        let orchestrator = TranslationOrchestrator(primaryBackend: primary, fallbackBackend: fallback)

        let result = try await orchestrator.translate(
            LocalTranslationRequest(
                text: "hello world",
                direction: .englishToChinese,
                captureSource: .clipboard,
                mode: .quick
            )
        )

        XCTAssertEqual(result.output, "fallback output")
        XCTAssertEqual(result.backendIdentifier, "local:fallback")
    }
}
