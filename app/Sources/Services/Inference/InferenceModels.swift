import Foundation

struct InferencePrompt: Sendable {
    let systemMessage: String
    let userMessage: String
    let temperature: Double
    let maxOutputTokens: Int
}

struct InferenceRawResult: Sendable {
    let output: String
    let rawResponse: String
}

enum InferenceError: LocalizedError, Equatable {
    case backendUnavailable
    case invalidResponse
    case timeout
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .backendUnavailable:
            return "Inference backend is unavailable."
        case .invalidResponse:
            return "Inference backend returned an invalid response."
        case .timeout:
            return "Inference request timed out."
        case .failed(let msg):
            return msg
        }
    }
}
