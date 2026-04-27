import Foundation

protocol IntentEngine: Sendable {
    func execute(_ request: IntentRequest) async throws -> IntentResult
}

final class DefaultIntentEngine: IntentEngine {
    private let backend: any InferenceBackend
    private let registry: IntentRegistry

    init(backend: any InferenceBackend, registry: IntentRegistry) {
        self.backend = backend
        self.registry = registry
    }

    func execute(_ request: IntentRequest) async throws -> IntentResult {
        let trimmed = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw IntentError.emptyInput
        }

        guard let handler = registry.handler(for: request.intent) else {
            throw IntentError.noHandlerRegistered(request.intent)
        }

        let sanitizedRequest = IntentRequest(
            intent: request.intent,
            text: trimmed,
            captureSource: request.captureSource,
            deliveryMode: request.deliveryMode,
            translateDirection: request.translateDirection,
            translateMode: request.translateMode
        )

        let prompt = try handler.buildPrompt(for: sanitizedRequest)

        let clock = ContinuousClock()
        let start = clock.now
        let raw = try await backend.infer(prompt)
        let latencyMs = Int((clock.now - start) / .milliseconds(1))

        let output = try handler.postprocess(raw.output, for: sanitizedRequest)

        return IntentResult(
            intent: sanitizedRequest.intent,
            input: sanitizedRequest.text,
            output: output,
            backendIdentifier: backend.identifier,
            latencyMs: latencyMs
        )
    }
}
