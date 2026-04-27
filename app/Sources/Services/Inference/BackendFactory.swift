import Foundation

@MainActor
enum BackendFactory {
    static func makeDefaultBackend(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        modelManager: ModelManager
    ) -> any InferenceBackend {
        if let ollama = makeOllamaBackend(environment: environment, modelManager: modelManager) {
            return ollama
        }
        modelManager.markUnavailable(
            reason: "Set MENUBAR_TRANSLATOR_OLLAMA_MODEL (e.g. gemma4:e4b) to enable inference."
        )
        return MockBackend()
    }

    private static func makeOllamaBackend(
        environment: [String: String],
        modelManager: ModelManager
    ) -> OllamaBackend? {
        guard
            let modelName = environment["MENUBAR_TRANSLATOR_OLLAMA_MODEL"]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !modelName.isEmpty
        else {
            return nil
        }

        let rawBaseURL = environment["MENUBAR_TRANSLATOR_OLLAMA_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURLString = (rawBaseURL.flatMap { $0.isEmpty ? nil : $0 }) ?? "http://localhost:11434"

        guard let baseURL = URL(string: baseURLString) else {
            modelManager.markUnavailable(reason: "Invalid MENUBAR_TRANSLATOR_OLLAMA_URL: \(baseURLString)")
            return nil
        }

        let timeout = TimeInterval(environment["MENUBAR_TRANSLATOR_OLLAMA_TIMEOUT"] ?? "") ?? 120
        modelManager.markReady()

        return OllamaBackend(
            configuration: OllamaConfiguration(
                baseURL: baseURL,
                modelName: modelName,
                requestTimeout: timeout
            )
        )
    }
}
