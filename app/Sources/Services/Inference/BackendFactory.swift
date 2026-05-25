import Foundation

@MainActor
enum BackendFactory {
    static func makeDefaultBackend(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        modelManager: ModelManager,
        loader: any MLXModelLoading = MLXModelLoader()
    ) -> any InferenceBackend {
        let configuration = MLXConfiguration(environment: environment)
        return MLXBackend(
            configuration: configuration,
            loader: loader,
            modelManager: modelManager
        )
    }

    static func makeDefaultModelDownloader(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        modelManager: ModelManager,
        loader: any MLXModelLoading = MLXModelLoader()
    ) -> any ModelDownloading {
        MLXModelDownloader(
            configuration: MLXConfiguration(environment: environment),
            loader: loader,
            modelManager: modelManager
        )
    }
}
