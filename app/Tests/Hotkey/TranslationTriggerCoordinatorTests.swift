import XCTest
@testable import Nib

private struct TriggerStubTextSource: SanitizedTextSource {
    let text: String

    func readSanitizedText(maxLength: Int) throws -> String {
        text
    }
}

private struct EchoLocalTranslationBackend: LocalTranslationBackend {
    let identifier = "local:echo"

    func translate(_ request: LocalTranslationRequest) async throws -> LocalTranslationOutput {
        LocalTranslationOutput(
            text: "\(request.captureSource.rawValue):\(request.text)",
            rawText: "\(request.captureSource.rawValue):\(request.text)"
        )
    }
}

private struct TriggerUnusedIntentEngine: IntentEngine {
    func execute(_ request: IntentRequest) async throws -> IntentResult {
        XCTFail("quick translate should use LocalTranslationBackend")
        return IntentResult(
            intent: request.intent,
            input: request.text,
            output: "unexpected",
            backendIdentifier: "unexpected",
            latencyMs: 0
        )
    }
}

final class TranslationTriggerCoordinatorTests: XCTestCase {
    func testTranslateFromPreferredSourceUsesSelectedTextAndLocalBackend() async throws {
        let textCaptureCoordinator = TextCaptureCoordinator(
            selectedTextSource: TriggerStubTextSource(text: "selected text"),
            clipboardTextSource: TriggerStubTextSource(text: "clipboard text")
        )
        let translationOrchestrator = TranslationOrchestrator(
            primaryBackend: EchoLocalTranslationBackend()
        )
        let coordinator = TranslationTriggerCoordinator(
            clipboardTextSource: ClipboardTextSource(),
            intentEngine: TriggerUnusedIntentEngine(),
            textCaptureCoordinator: textCaptureCoordinator,
            translationOrchestrator: translationOrchestrator
        )

        let result = try await coordinator.translateFromPreferredSource(
            direction: .englishToChinese,
            mode: .quick
        )

        XCTAssertEqual(result.input, "selected text")
        XCTAssertEqual(result.output, "selection:selected text")
        XCTAssertEqual(result.backendIdentifier, "local:echo")
    }
}
