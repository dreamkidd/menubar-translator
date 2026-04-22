import Foundation

struct LlamaCppTranslationEngine: TranslationEngine {
    let backend: LlamaCppBackend

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        let sanitizedInput = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitizedInput.isEmpty else {
            throw TranslationError.emptyInput
        }

        let prompt = buildPrompt(for: request, input: sanitizedInput)
        let output = try await backend.generate(prompt: prompt, options: request.options)
        let translated = try sanitizeOutput(output, mode: request.options.mode)

        return TranslationResult(
            sourceText: sanitizedInput,
            translatedText: translated,
            detectedSourceLanguage: request.direction.sourceLanguageCode,
            targetLanguage: request.direction.targetLanguageCode,
            sourceType: request.sourceType,
            rawOutput: output
        )
    }

    private func buildPrompt(for request: TranslationRequest, input: String) -> String {
        let direction: String
        switch request.direction {
        case .englishToChinese:
            direction = "English to Chinese"
        case .chineseToEnglish:
            direction = "Chinese to English"
        }

        if request.options.mode == .quick {
            return """
            You are a translation engine.
            Translate the input from \(direction).
            Output only the translated text.
            Do not add explanations, notes, or reasoning.

            Input:
            \(input)
            """
        }

        return """
        You are a bilingual assistant.
        Translate the input from \(direction).
        Provide a concise translation.

        Input:
        \(input)
        """
    }

    private func sanitizeOutput(_ output: String, mode: TranslationMode) throws -> String {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.invalidModelOutput
        }

        let forbiddenHints = ["<think>", "</think>", "Reasoning:", "Thought:"]
        if mode == .quick, forbiddenHints.contains(where: { trimmed.localizedCaseInsensitiveContains($0) }) {
            throw TranslationError.outputPolicyViolation
        }

        let cleaned = trimmed
            .replacingOccurrences(of: "Translation:", with: "")
            .replacingOccurrences(of: "翻译:", with: "")
            .replacingOccurrences(of: "译文:", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else {
            throw TranslationError.invalidModelOutput
        }

        return cleaned
    }
}
