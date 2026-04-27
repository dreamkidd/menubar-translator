import Foundation

struct TranslateHandler: IntentHandler {
    let intent: Intent = .translate

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        guard let direction = request.translateDirection else {
            throw IntentError.missingParameters("translateDirection is required for Translate intent")
        }
        let mode = request.translateMode ?? .quick

        let directionName: String
        switch direction {
        case .englishToChinese:
            directionName = "English to Chinese"
        case .chineseToEnglish:
            directionName = "Chinese to English"
        }

        let systemPrompt: String
        switch mode {
        case .quick:
            systemPrompt = """
            You are a translation engine. Translate the user's input from \(directionName). \
            Output only the translated text. Do not include explanations, notes, reasoning, or labels.
            """
        case .assistant:
            systemPrompt = """
            You are a bilingual assistant. Translate the user's input from \(directionName). \
            Provide a concise, faithful translation.
            """
        }

        let options: TranslationOptions
        switch mode {
        case .quick:
            options = .quickDefault
        case .assistant:
            options = .assistantDefault
        }

        return InferencePrompt(
            systemMessage: systemPrompt,
            userMessage: request.text,
            temperature: options.temperature,
            maxOutputTokens: options.maxOutputTokens
        )
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw IntentError.invalidModelOutput
        }

        if request.translateMode == .quick {
            let forbiddenHints = ["<think>", "</think>", "Reasoning:", "Thought:"]
            if forbiddenHints.contains(where: { trimmed.localizedCaseInsensitiveContains($0) }) {
                throw IntentError.outputPolicyViolation
            }
        }

        let cleaned = trimmed
            .replacingOccurrences(of: "Translation:", with: "")
            .replacingOccurrences(of: "翻译:", with: "")
            .replacingOccurrences(of: "译文:", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else {
            throw IntentError.invalidModelOutput
        }
        return cleaned
    }
}
