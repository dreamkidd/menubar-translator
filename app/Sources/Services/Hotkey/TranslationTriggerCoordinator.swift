import Foundation

struct TranslationTriggerCoordinator {
    let clipboardTextSource: ClipboardTextSource
    let intentEngine: any IntentEngine
    let textCaptureCoordinator: TextCaptureCoordinator
    let translationOrchestrator: TranslationOrchestrator?

    init(
        clipboardTextSource: ClipboardTextSource,
        intentEngine: any IntentEngine,
        textCaptureCoordinator: TextCaptureCoordinator? = nil,
        translationOrchestrator: TranslationOrchestrator? = nil
    ) {
        self.clipboardTextSource = clipboardTextSource
        self.intentEngine = intentEngine
        self.textCaptureCoordinator = textCaptureCoordinator ?? TextCaptureCoordinator(
            clipboardTextSource: clipboardTextSource
        )
        self.translationOrchestrator = translationOrchestrator
    }

    func translateFromPreferredSource(
        direction: LanguageDirection,
        mode: TranslationMode
    ) async throws -> IntentResult {
        guard let translationOrchestrator else {
            return try await translateFromClipboard(direction: direction, mode: mode)
        }

        let capturedText = try textCaptureCoordinator.readPreferredText()
        let result = try await translationOrchestrator.translate(
            LocalTranslationRequest(
                text: capturedText.text,
                direction: direction,
                captureSource: capturedText.source,
                mode: mode
            )
        )

        return IntentResult(
            intent: .translate,
            input: result.input,
            output: result.output,
            backendIdentifier: result.backendIdentifier,
            latencyMs: result.latencyMs
        )
    }

    func translateFromClipboard(
        direction: LanguageDirection,
        mode: TranslationMode
    ) async throws -> IntentResult {
        let text = try clipboardTextSource.readSanitizedText()
        let request = IntentRequest(
            intent: .translate,
            text: text,
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: direction,
            translateMode: mode
        )
        return try await intentEngine.execute(request)
    }
}
