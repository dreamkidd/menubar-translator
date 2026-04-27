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

struct OllamaBackend: InferenceBackend {
    let configuration: OllamaConfiguration
    let session: URLSession

    init(configuration: OllamaConfiguration, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    var identifier: String {
        "ollama:\(configuration.modelName)"
    }

    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        let body = ChatRequestBody(
            model: configuration.modelName,
            messages: [
                ChatMessage(role: "system", content: prompt.systemMessage),
                ChatMessage(role: "user", content: prompt.userMessage)
            ],
            stream: false,
            options: ChatOptions(
                temperature: prompt.temperature,
                numPredict: prompt.maxOutputTokens
            )
        )

        let url = configuration.baseURL.appendingPathComponent("api/chat")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = configuration.requestTimeout
        urlRequest.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw InferenceError.timeout
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet:
                throw InferenceError.backendUnavailable
            default:
                throw InferenceError.failed(urlError.localizedDescription)
            }
        } catch {
            throw InferenceError.failed(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw InferenceError.invalidResponse
        }

        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            switch http.statusCode {
            case 404:
                throw InferenceError.failed("Ollama: model '\(configuration.modelName)' not found. Run `ollama pull \(configuration.modelName)`.")
            case 500..<600:
                throw InferenceError.backendUnavailable
            default:
                throw InferenceError.failed("Ollama error (\(http.statusCode)): \(body)")
            }
        }

        let decoded: ChatResponseBody
        do {
            decoded = try JSONDecoder().decode(ChatResponseBody.self, from: data)
        } catch {
            throw InferenceError.invalidResponse
        }

        let rawString = String(data: data, encoding: .utf8) ?? ""
        return InferenceRawResult(output: decoded.message.content, rawResponse: rawString)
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
}
