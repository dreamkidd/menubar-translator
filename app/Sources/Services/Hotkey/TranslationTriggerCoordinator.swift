import Foundation

struct TranslationTriggerCoordinator {
    let clipboardTextSource: ClipboardTextSource
    let translationEngine: TranslationEngine

    func translateFromClipboard(
        direction: LanguageDirection,
        options: TranslationOptions
    ) async throws -> TranslationResult {
        let text = try clipboardTextSource.readSanitizedText()
        let request = TranslationRequest(
            text: text,
            direction: direction,
            sourceType: .clipboard,
            options: options
        )
        return try await translationEngine.translate(request)
    }
}
