import Foundation

@MainActor
enum EngineFactory {
    static func makeDefaultTranslationEngine(modelManager: ModelManager) -> TranslationEngine {
        let environment = ProcessInfo.processInfo.environment
        let configuredModelPath = environment["MENUBAR_TRANSLATOR_MODEL_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let modelPath = configuredModelPath, !modelPath.isEmpty else {
            modelManager.markUnavailable(reason: "Set MENUBAR_TRANSLATOR_MODEL_PATH to enable llama.cpp.")
            return MockTranslationEngine()
        }

        guard FileManager.default.fileExists(atPath: modelPath) else {
            modelManager.markUnavailable(reason: "Model file not found at: \(modelPath)")
            return MockTranslationEngine()
        }

        let contextSize = Int(environment["MENUBAR_TRANSLATOR_CONTEXT_SIZE"] ?? "") ?? 2048
        let threads = Int(environment["MENUBAR_TRANSLATOR_THREADS"] ?? "") ?? ProcessInfo.processInfo.processorCount

        let backend = LlamaCppBackend(
            configuration: LlamaCppConfiguration(
                modelPath: modelPath,
                contextSize: contextSize,
                threadCount: threads
            ),
            bridge: LlamaCppBridgeProvider.makeDefaultBridge()
        )

        guard backend.bridge.isAvailable else {
            let reason = backend.bridge.unavailableReason ?? "llama.cpp bridge is unavailable."
            modelManager.markUnavailable(reason: reason)
            return MockTranslationEngine()
        }

        modelManager.markReady()
        return LlamaCppTranslationEngine(backend: backend)
    }
}
