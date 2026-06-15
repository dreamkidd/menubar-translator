import Foundation

struct TranslationOrchestrator: Sendable {
    let primaryBackend: any LocalTranslationBackend
    let fallbackBackend: (any LocalTranslationBackend)?

    init(
        primaryBackend: any LocalTranslationBackend,
        fallbackBackend: (any LocalTranslationBackend)? = nil
    ) {
        self.primaryBackend = primaryBackend
        self.fallbackBackend = fallbackBackend
    }

    func translate(_ request: LocalTranslationRequest) async throws -> LocalTranslationResult {
        do {
            return try await translate(request, using: primaryBackend)
        } catch {
            guard shouldUseFallback(for: error), let fallbackBackend else {
                throw error
            }
            return try await translate(request, using: fallbackBackend)
        }
    }

    private func translate(
        _ request: LocalTranslationRequest,
        using backend: any LocalTranslationBackend
    ) async throws -> LocalTranslationResult {
        let trimmed = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw IntentError.emptyInput
        }

        let sanitizedRequest = LocalTranslationRequest(
            text: trimmed,
            direction: request.direction,
            captureSource: request.captureSource,
            mode: request.mode
        )

        let clock = ContinuousClock()
        let start = clock.now
        let output = try await backend.translate(sanitizedRequest)
        let latencyMs = Int((clock.now - start) / .milliseconds(1))

        let cleaned = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw LocalTranslationError.invalidOutput
        }

        return LocalTranslationResult(
            input: sanitizedRequest.text,
            output: cleaned,
            direction: sanitizedRequest.direction,
            captureSource: sanitizedRequest.captureSource,
            backendIdentifier: backend.identifier,
            latencyMs: latencyMs
        )
    }

    private func shouldUseFallback(for error: Error) -> Bool {
        guard let error = error as? LocalTranslationError else {
            return false
        }

        switch error {
        case .backendUnavailable, .modelUnavailable, .unsupportedLanguagePair:
            return true
        case .invalidOutput, .failed:
            return false
        }
    }
}
