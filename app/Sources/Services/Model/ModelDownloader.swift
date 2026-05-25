import Foundation

protocol ModelDownloading: Sendable {
    func refreshAvailability() async
    func downloadModel() async throws
}

struct MLXModelDownloader: ModelDownloading {
    let configuration: MLXConfiguration
    let loader: any MLXModelLoading
    let modelManager: ModelManager

    init(
        configuration: MLXConfiguration,
        loader: any MLXModelLoading = MLXModelLoader(),
        modelManager: ModelManager
    ) {
        self.configuration = configuration
        self.loader = loader
        self.modelManager = modelManager
    }

    func refreshAvailability() async {
        await loader.refreshAvailability(
            for: configuration,
            modelManager: modelManager
        )
    }

    func downloadModel() async throws {
        ModelDownloadDiagnostics.info(
            ModelDownloadLogMessage.event("downloader_begin", modelID: configuration.modelID)
        )
        try await loader.downloadModel(
            for: configuration,
            modelManager: modelManager
        )
        ModelDownloadDiagnostics.info(
            ModelDownloadLogMessage.event("downloader_finished", modelID: configuration.modelID)
        )
    }
}
