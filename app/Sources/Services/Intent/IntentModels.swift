import Foundation

struct IntentRequest: Sendable {
    let intent: Intent
    let text: String
    let captureSource: CaptureSource
    let deliveryMode: IntentDeliveryMode
    let translateDirection: LanguageDirection?
    let translateMode: TranslationMode?
}

struct IntentResult: Sendable {
    let intent: Intent
    let input: String
    let output: String
    let backendIdentifier: String
    let latencyMs: Int
}

enum IntentError: LocalizedError, Equatable {
    case emptyInput
    case noHandlerRegistered(Intent)
    case missingParameters(String)
    case backendUnavailable
    case backendFailed(String)
    case invalidModelOutput
    case outputPolicyViolation
    case timeout

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "No text was provided."
        case .noHandlerRegistered(let intent):
            return "No handler registered for \(intent.displayName)."
        case .missingParameters(let detail):
            return "Missing parameters: \(detail)."
        case .backendUnavailable:
            return "The inference backend is not available."
        case .backendFailed(let detail):
            return detail
        case .invalidModelOutput:
            return "The model output was empty or invalid."
        case .outputPolicyViolation:
            return "The model response contained extra content."
        case .timeout:
            return "The request timed out."
        }
    }
}
