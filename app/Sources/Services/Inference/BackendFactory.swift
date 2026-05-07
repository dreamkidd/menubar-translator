import Foundation

@MainActor
enum BackendFactory {
    static func makeDefaultBackend(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        modelManager: ModelManager
    ) -> any InferenceBackend {
        let configuration = MLXConfiguration(environment: environment)
        return MLXBackend(
            configuration: configuration,
            modelManager: modelManager
        )
    }
}
