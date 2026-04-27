import Foundation

struct TranslationTriggerCoordinator {
    let clipboardTextSource: ClipboardTextSource
    let intentEngine: any IntentEngine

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
