import Foundation

struct OllamaConfiguration: Sendable {
    let baseURL: URL
    let modelName: String
    let requestTimeout: TimeInterval

    init(baseURL: URL, modelName: String, requestTimeout: TimeInterval = 120) {
        self.baseURL = baseURL
        self.modelName = modelName
        self.requestTimeout = requestTimeout
    }
}

struct OllamaTranslationEngine: TranslationEngine {
    let configuration: OllamaConfiguration
    let session: URLSession

    init(configuration: OllamaConfiguration, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        let sanitizedInput = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitizedInput.isEmpty else {
            throw TranslationError.emptyInput
        }

        let chatRequest = buildChatRequest(for: request, input: sanitizedInput)
        let rawOutput = try await sendChat(chatRequest)
        let translated = try sanitizeOutput(rawOutput, mode: request.options.mode)

        return TranslationResult(
            sourceText: sanitizedInput,
            translatedText: translated,
            detectedSourceLanguage: request.direction.sourceLanguageCode,
            targetLanguage: request.direction.targetLanguageCode,
            sourceType: request.sourceType,
            rawOutput: rawOutput
        )
    }

    private struct ChatMessage: Codable {
        let role: String
        let content: String
    }

    private struct ChatOptions: Codable {
        let temperature: Double
        let numPredict: Int

        enum CodingKeys: String, CodingKey {
            case temperature
            case numPredict = "num_predict"
        }
    }

    private struct ChatRequestBody: Codable {
        let model: String
        let messages: [ChatMessage]
        let stream: Bool
        let options: ChatOptions
    }

    private struct ChatResponseBody: Codable {
        let message: ChatMessage
        let done: Bool?
    }

    private struct ErrorResponseBody: Codable {
        let error: String
    }

    private func buildChatRequest(for request: TranslationRequest, input: String) -> ChatRequestBody {
        let directionName: String
        switch request.direction {
        case .englishToChinese:
            directionName = "English to Chinese"
        case .chineseToEnglish:
            directionName = "Chinese to English"
        }

        let systemPrompt: String
        if request.options.mode == .quick {
            systemPrompt = """
            You are a translation engine. Translate the user's input from \(directionName). \
            Output only the translated text. Do not include explanations, notes, reasoning, or labels.
            """
        } else {
            systemPrompt = """
            You are a bilingual assistant. Translate the user's input from \(directionName). \
            Provide a concise, faithful translation.
            """
        }

        return ChatRequestBody(
            model: configuration.modelName,
            messages: [
                ChatMessage(role: "system", content: systemPrompt),
                ChatMessage(role: "user", content: input)
            ],
            stream: false,
            options: ChatOptions(
                temperature: request.options.temperature,
                numPredict: request.options.maxOutputTokens
            )
        )
    }

    private func sendChat(_ body: ChatRequestBody) async throws -> String {
        let url = configuration.baseURL.appendingPathComponent("api/chat")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = configuration.requestTimeout

        do {
            urlRequest.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw TranslationError.translationFailed(
                "Failed to encode Ollama request: \(error.localizedDescription)"
            )
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let urlError as URLError {
            switch urlError.code {
            case .cannotConnectToHost, .cannotFindHost, .timedOut, .networkConnectionLost:
                throw TranslationError.engineUnavailable
            default:
                throw TranslationError.translationFailed(
                    "Ollama request failed: \(urlError.localizedDescription)"
                )
            }
        } catch {
            throw TranslationError.translationFailed(
                "Ollama request failed: \(error.localizedDescription)"
            )
        }

        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.translationFailed("Invalid response from Ollama.")
        }

        guard (200..<300).contains(http.statusCode) else {
            let message: String
            if let errorBody = try? JSONDecoder().decode(ErrorResponseBody.self, from: data) {
                message = errorBody.error
            } else {
                message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            }
            throw TranslationError.translationFailed("Ollama error (\(http.statusCode)): \(message)")
        }

        let decoded: ChatResponseBody
        do {
            decoded = try JSONDecoder().decode(ChatResponseBody.self, from: data)
        } catch {
            throw TranslationError.invalidModelOutput
        }

        return decoded.message.content
    }

    private func sanitizeOutput(_ output: String, mode: TranslationMode) throws -> String {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.invalidModelOutput
        }

        if mode == .quick {
            let forbiddenHints = ["<think>", "</think>", "Reasoning:", "Thought:"]
            if forbiddenHints.contains(where: { trimmed.localizedCaseInsensitiveContains($0) }) {
                throw TranslationError.outputPolicyViolation
            }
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
