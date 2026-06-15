import Foundation
import Translation

protocol AppleTranslationRunning: Sendable {
    func translate(_ request: LocalTranslationRequest) async throws -> String
}

enum AppleTranslationSystemError: Error, Equatable {
    case unsupportedLanguagePair
    case languageModelNotInstalled
    case timedOut
    case unavailable(String)
    case failed(String)
}

struct AppleTranslationBackend: LocalTranslationBackend {
    let runner: any AppleTranslationRunning

    init(runner: any AppleTranslationRunning) {
        self.runner = runner
    }

    var identifier: String {
        "apple-translation"
    }

    func translate(_ request: LocalTranslationRequest) async throws -> LocalTranslationOutput {
        do {
            let rawText = try await runner.translate(request)
            let cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else {
                throw LocalTranslationError.invalidOutput
            }
            return LocalTranslationOutput(text: cleaned, rawText: rawText)
        } catch AppleTranslationSystemError.unsupportedLanguagePair {
            throw LocalTranslationError.unsupportedLanguagePair(
                source: request.direction.sourceLanguageCode,
                target: request.direction.targetLanguageCode
            )
        } catch AppleTranslationSystemError.languageModelNotInstalled {
            throw LocalTranslationError.modelUnavailable(
                "Apple Translation language package is not installed for \(request.direction.sourceLanguageCode) to \(request.direction.targetLanguageCode)."
            )
        } catch AppleTranslationSystemError.timedOut {
            throw LocalTranslationError.backendUnavailable(
                "Apple Translation did not respond before the local timeout."
            )
        } catch AppleTranslationSystemError.unavailable(let reason) {
            throw LocalTranslationError.backendUnavailable(reason)
        } catch AppleTranslationSystemError.failed(let reason) {
            throw LocalTranslationError.failed(reason)
        } catch let error as LocalTranslationError {
            throw error
        } catch {
            throw LocalTranslationError.failed(error.localizedDescription)
        }
    }
}

extension AppleTranslationBackend {
    static func makeSystemIfAvailable() -> AppleTranslationBackend? {
        if #available(macOS 26.0, *) {
            return AppleTranslationBackend(runner: AppleTranslationSystemRunner())
        }
        return nil
    }
}

@available(macOS 26.0, *)
private struct AppleTranslationSystemRunner: AppleTranslationRunning {
    private let timeoutNanoseconds: UInt64 = 2_000_000_000

    func translate(_ request: LocalTranslationRequest) async throws -> String {
        let source = Locale.Language(languageCode: Locale.LanguageCode(request.direction.sourceLanguageCode))
        let target = Locale.Language(languageCode: Locale.LanguageCode(request.direction.targetLanguageCode))
        let availability = LanguageAvailability()

        do {
            let status = try await AsyncTimeout.run(timeoutNanoseconds: timeoutNanoseconds) {
                await availability.status(from: source, to: target)
            }
            switch status {
            case .installed:
                break
            case .supported:
                throw AppleTranslationSystemError.languageModelNotInstalled
            case .unsupported:
                throw AppleTranslationSystemError.unsupportedLanguagePair
            @unknown default:
                throw AppleTranslationSystemError.unavailable("Apple Translation returned an unknown language availability status.")
            }

            let session = TranslationSession(installedSource: source, target: target)
            let response = try await AsyncTimeout.run(timeoutNanoseconds: timeoutNanoseconds) {
                try await session.translate(request.text)
            }
            return response.targetText
        } catch let error as AppleTranslationSystemError {
            throw error
        } catch AsyncTimeoutError.timedOut {
            throw AppleTranslationSystemError.timedOut
        } catch {
            throw map(error)
        }
    }

    private func map(_ error: Error) -> AppleTranslationSystemError {
        if TranslationError.unsupportedSourceLanguage ~= error
            || TranslationError.unsupportedTargetLanguage ~= error
            || TranslationError.unsupportedLanguagePairing ~= error {
            return .unsupportedLanguagePair
        }

        if TranslationError.nothingToTranslate ~= error {
            return .failed("Apple Translation did not receive any text to translate.")
        }

        if TranslationError.notInstalled ~= error {
            return .languageModelNotInstalled
        }

        if TranslationError.internalError ~= error {
            return .failed("Apple Translation failed with an internal error.")
        }

        return .failed(error.localizedDescription)
    }
}

enum AsyncTimeoutError: Error, Equatable {
    case timedOut
}

enum AsyncTimeout {
    static func run<Value: Sendable>(
        timeoutNanoseconds: UInt64,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let state = AsyncTimeoutState<Value>()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let work = Task {
                    do {
                        let value = try await operation()
                        state.resume(continuation, with: .success(value))
                    } catch {
                        state.resume(continuation, with: .failure(error))
                    }
                }

                let timer = Task {
                    do {
                        try await Task.sleep(nanoseconds: timeoutNanoseconds)
                    } catch {
                        return
                    }
                    work.cancel()
                    state.resume(continuation, with: .failure(AsyncTimeoutError.timedOut))
                }

                state.installCancellation {
                    work.cancel()
                    timer.cancel()
                }
            }
        } onCancel: {
            state.cancel()
        }
    }
}

private final class AsyncTimeoutState<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false
    private var cancellation: (() -> Void)?

    func installCancellation(_ cancellation: @escaping () -> Void) {
        var shouldCancel = false
        lock.lock()
        if didResume {
            shouldCancel = true
        } else {
            self.cancellation = cancellation
        }
        lock.unlock()

        if shouldCancel {
            cancellation()
        }
    }

    func resume(
        _ continuation: CheckedContinuation<Value, Error>,
        with result: Result<Value, Error>
    ) {
        let cancellation: (() -> Void)?
        lock.lock()
        if didResume {
            lock.unlock()
            return
        }
        didResume = true
        cancellation = self.cancellation
        self.cancellation = nil
        lock.unlock()

        cancellation?()
        continuation.resume(with: result)
    }

    func cancel() {
        let cancellation: (() -> Void)?
        lock.lock()
        cancellation = self.cancellation
        self.cancellation = nil
        lock.unlock()

        cancellation?()
    }
}
