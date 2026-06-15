import Foundation
import OSLog

import HFAPI
import MLXLLM
import MLXLMCommon
import MLXLMHFAPI
import MLXLMTokenizers

struct MLXResponseGenerator: Sendable {
    let run: @Sendable (_ system: String, _ user: String, _ temperature: Double, _ maxTokens: Int) async throws -> String
}

enum MLXModelLoaderError: Error, Equatable, LocalizedError {
    case modelUnavailable(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .modelUnavailable(let message):
            return message
        case .invalidResponse:
            return "Invalid MLX model response."
        }
    }
}


enum MLXDownloadProgress {
    static func fraction(for progress: Progress) -> Double? {
        fraction(for: progress, minimumCompletedUnitCount: nil)
    }

    static func fraction(for progress: Progress, minimumCompletedUnitCount: Int64?) -> Double? {
        guard progress.totalUnitCount > 0 else {
            return nil
        }

        let completedUnitCount = max(progress.completedUnitCount, minimumCompletedUnitCount ?? 0)
        let fraction = max(
            progress.fractionCompleted,
            Double(completedUnitCount) / Double(progress.totalUnitCount)
        )
        guard fraction.isFinite else {
            return nil
        }

        return min(max(fraction, 0), 1)
    }

    static func completedBytes(for progress: Progress, minimumCompletedUnitCount: Int64? = nil) -> Int64? {
        guard let fraction = fraction(for: progress, minimumCompletedUnitCount: minimumCompletedUnitCount) else {
            return nil
        }
        return Int64((fraction * Double(progress.totalUnitCount)).rounded())
    }
}

enum HuggingFaceCacheLayout {
    static func repoCacheDirectory(
        for modelID: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        let repoDirectoryName = "models--" + modelID.replacingOccurrences(of: "/", with: "--")

        if let hubCache = nonEmptyPath(environment["HUGGINGFACE_HUB_CACHE"]) {
            return URL(fileURLWithPath: hubCache).appendingPathComponent(repoDirectoryName, isDirectory: true)
        }

        if let hfHome = nonEmptyPath(environment["HF_HOME"]) {
            return URL(fileURLWithPath: hfHome)
                .appendingPathComponent("hub", isDirectory: true)
                .appendingPathComponent(repoDirectoryName, isDirectory: true)
        }

        return homeDirectory
            .appendingPathComponent(".cache", isDirectory: true)
            .appendingPathComponent("huggingface", isDirectory: true)
            .appendingPathComponent("hub", isDirectory: true)
            .appendingPathComponent(repoDirectoryName, isDirectory: true)
    }

    static func incompleteBlobBytes(in repoCacheDirectory: URL, fileManager: FileManager = .default) -> Int64 {
        let blobsDirectory = repoCacheDirectory.appendingPathComponent("blobs", isDirectory: true)
        guard let enumerator = fileManager.enumerator(
            at: blobsDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return 0
        }

        var totalBytes: Int64 = 0
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "incomplete" {
            guard let resourceValues = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  resourceValues.isRegularFile == true,
                  let fileSize = resourceValues.fileSize else {
                continue
            }
            totalBytes += Int64(fileSize)
        }
        return totalBytes
    }

    private static func nonEmptyPath(_ path: String?) -> String? {
        guard let path, !path.isEmpty else {
            return nil
        }
        return path
    }
}

enum MLXDownloadSelection {
    static let modelFilePatterns = ["*.safetensors", "*.json", "*.jinja"]
}

enum ModelDownloadLogMessage {
    static func event(_ name: String, modelID: String, detail: String? = nil) -> String {
        if let detail, !detail.isEmpty {
            return "model_download \(name) model=\(modelID) \(detail)"
        }
        return "model_download \(name) model=\(modelID)"
    }

    static func progress(
        modelID: String,
        file: String?,
        completedBytes: Int64,
        totalBytes: Int64
    ) -> String {
        let safeTotalBytes = max(totalBytes, 0)
        let safeCompletedBytes = min(max(completedBytes, 0), safeTotalBytes)
        let percent = safeTotalBytes > 0
            ? Double(safeCompletedBytes) / Double(safeTotalBytes) * 100
            : 0
        let percentText = String(format: "%.2f", percent)
        let fileText = file ?? "aggregate"
        return "model_download progress model=\(modelID) file=\(fileText) bytes=\(safeCompletedBytes)/\(safeTotalBytes) percent=\(percentText)"
    }

    static func errorDescription(for error: Error) -> String {
        let nsError = error as NSError
        var parts = ["\(nsError.domain) Code=\(nsError.code)"]

        let description = nsError.localizedDescription
        if !description.isEmpty {
            parts.append(description)
        }

        if let failingURL = failingURL(from: nsError) {
            parts.append("url=\(failingURL)")
        }

        if let underlyingError = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("underlying=\(underlyingError.domain) Code=\(underlyingError.code)")
        }

        return parts.joined(separator: " ")
    }

    private static func failingURL(from error: NSError) -> String? {
        if let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL {
            return sanitizedURL(url.absoluteString)
        }

        if let urlString = error.userInfo[NSURLErrorFailingURLStringErrorKey] as? String {
            return sanitizedURL(urlString)
        }

        return nil
    }

    private static func sanitizedURL(_ rawValue: String) -> String {
        if var components = URLComponents(string: rawValue) {
            components.query = nil
            components.fragment = nil
            if let sanitized = components.string {
                return sanitized
            }
        }

        return rawValue.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawValue
    }
}

enum ModelDownloadDiagnostics {
    private static let logger = Logger(subsystem: "com.dreamkidd.nib", category: "ModelDownload")

    static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }
}

final class MLXDownloadProgressReporter: @unchecked Sendable {
    private let modelManager: ModelManager
    private let modelID: String
    private let minimumCompletedUnitCountProvider: @Sendable () -> Int64
    private let pollingIntervalNanoseconds: UInt64
    private let lock = NSLock()
    private var progress: Progress?
    private var lastPublishedFraction: Double?
    private var lastLoggedPercent: Int?

    init(
        modelManager: ModelManager,
        modelID: String,
        minimumCompletedUnitCount: Int64 = 0,
        minimumCompletedUnitCountProvider: (@Sendable () -> Int64)? = nil,
        pollingIntervalNanoseconds: UInt64 = 250_000_000
    ) {
        self.modelManager = modelManager
        self.modelID = modelID
        self.minimumCompletedUnitCountProvider = minimumCompletedUnitCountProvider ?? {
            minimumCompletedUnitCount
        }
        self.pollingIntervalNanoseconds = pollingIntervalNanoseconds
    }

    func receive(_ progress: Progress) {
        lock.lock()
        self.progress = progress
        lock.unlock()

        publishCurrentProgress()
    }

    func startPolling() -> Task<Void, Never> {
        Task { [weak self] in
            while !Task.isCancelled {
                guard let self else {
                    return
                }
                try? await Task.sleep(nanoseconds: pollingIntervalNanoseconds)
                publishCurrentProgress()
            }
        }
    }

    private func publishCurrentProgress() {
        let snapshot = currentSnapshot()
        let fraction = snapshot?.fraction

        lock.lock()
        let shouldPublish = fraction != lastPublishedFraction
        if shouldPublish {
            lastPublishedFraction = fraction
        }
        lock.unlock()

        guard shouldPublish else {
            return
        }

        Task { @MainActor [modelManager] in
            modelManager.updateDownloadProgress(fraction)
        }

        if let snapshot {
            logProgress(snapshot)
        }
    }

    private func currentSnapshot() -> (fraction: Double, completedBytes: Int64, totalBytes: Int64)? {
        lock.lock()
        let progress = self.progress
        lock.unlock()

        guard let progress else {
            return nil
        }
        let minimumCompletedUnitCount = minimumCompletedUnitCountProvider()
        if minimumCompletedUnitCount > 0 {
            guard progress.totalUnitCount > 0 else {
                return nil
            }
            let completedBytes = min(max(minimumCompletedUnitCount, 0), progress.totalUnitCount)
            let fraction = min(max(Double(completedBytes) / Double(progress.totalUnitCount), 0), 1)
            return (
                fraction: fraction,
                completedBytes: completedBytes,
                totalBytes: progress.totalUnitCount
            )
        }
        guard let fraction = MLXDownloadProgress.fraction(
            for: progress,
            minimumCompletedUnitCount: minimumCompletedUnitCount
        ) else {
            return nil
        }
        let completedBytes = MLXDownloadProgress.completedBytes(
            for: progress,
            minimumCompletedUnitCount: minimumCompletedUnitCount
        ) ?? max(progress.completedUnitCount, minimumCompletedUnitCount)
        return (
            fraction: fraction,
            completedBytes: completedBytes,
            totalBytes: progress.totalUnitCount
        )
    }

    private func logProgress(_ snapshot: (fraction: Double, completedBytes: Int64, totalBytes: Int64)) {
        let percent = Int((snapshot.fraction * 100).rounded(.down))

        lock.lock()
        let shouldLog = percent != lastLoggedPercent
        if shouldLog {
            lastLoggedPercent = percent
        }
        lock.unlock()

        guard shouldLog else {
            return
        }

        ModelDownloadDiagnostics.info(
            ModelDownloadLogMessage.progress(
                modelID: modelID,
                file: nil,
                completedBytes: snapshot.completedBytes,
                totalBytes: snapshot.totalBytes
            )
        )
    }
}

protocol MLXModelLoading: Sendable {
    func refreshAvailability(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async

    func downloadModel(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws

    func responseGenerator(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> MLXResponseGenerator
}

actor MLXModelLoader: MLXModelLoading {
    private var cachedModelID: String?
    private var cachedContainer: ModelContainer?

    func refreshAvailability(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async {
        let client = configuration.makeHubClient()
        guard Repo.ID(rawValue: configuration.modelID) != nil else {
            await MainActor.run {
                modelManager.markUnavailable(reason: "Invalid Hugging Face repository ID: \(configuration.modelID)")
            }
            return
        }

        await MainActor.run {
            modelManager.markChecking()
        }

        if hasCachedSnapshot(for: configuration, client: client) {
            ModelDownloadDiagnostics.info(
                ModelDownloadLogMessage.event("availability_cache_hit", modelID: configuration.modelID)
            )
            await MainActor.run {
                modelManager.markDownloaded()
            }
        } else {
            ModelDownloadDiagnostics.info(
                ModelDownloadLogMessage.event("availability_cache_miss", modelID: configuration.modelID)
            )
            await MainActor.run {
                modelManager.markIdle()
            }
        }
    }

    func downloadModel(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws {
        ModelDownloadDiagnostics.info(
            ModelDownloadLogMessage.event("download_requested", modelID: configuration.modelID)
        )
        let client = configuration.makeHubClient()
        guard Repo.ID(rawValue: configuration.modelID) != nil else {
            let message = "Invalid Hugging Face repository ID: \(configuration.modelID)"
            ModelDownloadDiagnostics.error(
                ModelDownloadLogMessage.event("invalid_repository", modelID: configuration.modelID, detail: "error=\(message)")
            )
            await MainActor.run {
                modelManager.markUnavailable(reason: message)
            }
            throw MLXModelLoaderError.modelUnavailable(message)
        }

        if hasCachedSnapshot(for: configuration, client: client) {
            ModelDownloadDiagnostics.info(
                ModelDownloadLogMessage.event("cache_hit", modelID: configuration.modelID)
            )
            await MainActor.run {
                modelManager.markDownloaded()
            }
            return
        }

        ModelDownloadDiagnostics.info(
            ModelDownloadLogMessage.event("cache_miss", modelID: configuration.modelID)
        )
        await MainActor.run {
            modelManager.markDownloading(progress: 0)
        }

        do {
            let downloader = MLXHubDownloader(client: client)
            _ = try await withProgressReporting(modelManager: modelManager, modelID: configuration.modelID) {
                progressHandler in
                try await downloader.downloadResilientSnapshot(
                    id: configuration.modelID,
                    revision: "main",
                    matching: MLXDownloadSelection.modelFilePatterns,
                    useLatest: false,
                    retryHandler: { _, _, error in
                        let reason = ModelDownloadLogMessage.errorDescription(for: error)
                        await MainActor.run {
                            modelManager.markRetryingDownload(reason: reason)
                        }
                    },
                    progressHandler: progressHandler
                )
            }
            ModelDownloadDiagnostics.info(
                ModelDownloadLogMessage.event("download_finished", modelID: configuration.modelID)
            )
            await MainActor.run {
                modelManager.markDownloaded()
            }
        } catch {
            let message = errorMessage(for: error)
            ModelDownloadDiagnostics.error(
                ModelDownloadLogMessage.event("download_failed", modelID: configuration.modelID, detail: "error=\(message)")
            )
            await MainActor.run {
                modelManager.markUnavailable(reason: message)
            }
            throw MLXModelLoaderError.modelUnavailable(message)
        }
    }

    func responseGenerator(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> MLXResponseGenerator {
        let container = try await modelContainer(for: configuration, modelManager: modelManager)

        return MLXResponseGenerator { system, user, temperature, maxTokens in
            let session = ChatSession(
                container,
                instructions: system,
                generateParameters: GenerateParameters(
                    maxTokens: maxTokens,
                    temperature: Float(temperature)
                )
            )
            return try await session.respond(to: user)
        }
    }

    private func modelContainer(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> ModelContainer {
        if cachedModelID == configuration.modelID, let cachedContainer {
            return cachedContainer
        }

        let client = configuration.makeHubClient()
        let hasCachedSnapshot = hasCachedSnapshot(for: configuration, client: client)
        ModelDownloadDiagnostics.info(
            ModelDownloadLogMessage.event(
                "load_requested",
                modelID: configuration.modelID,
                detail: "cache=\(hasCachedSnapshot ? "hit" : "miss")"
            )
        )
        await MainActor.run {
            if hasCachedSnapshot {
                modelManager.markLoading()
            } else {
                modelManager.markDownloading(progress: 0)
            }
        }

        do {
            let downloader = MLXHubDownloader(client: client)
            let container = try await withProgressReporting(modelManager: modelManager, modelID: configuration.modelID) { progressHandler in
                try await loadModelContainer(
                    from: downloader,
                    using: TokenizersLoader(),
                    id: configuration.modelID,
                    progressHandler: progressHandler
                )
            }

            cachedModelID = configuration.modelID
            cachedContainer = container

            await MainActor.run {
                modelManager.markReady()
            }
            ModelDownloadDiagnostics.info(
                ModelDownloadLogMessage.event("load_finished", modelID: configuration.modelID)
            )

            return container
        } catch {
            let message = errorMessage(for: error)
            ModelDownloadDiagnostics.error(
                ModelDownloadLogMessage.event("load_failed", modelID: configuration.modelID, detail: "error=\(message)")
            )
            await MainActor.run {
                modelManager.markUnavailable(reason: message)
            }
            throw MLXModelLoaderError.modelUnavailable(message)
        }
    }

    private func errorMessage(for error: Error) -> String {
        if let localized = (error as? LocalizedError)?.errorDescription, !localized.isEmpty {
            return localized
        }
        return ModelDownloadLogMessage.errorDescription(for: error)
    }

    private func hasCachedSnapshot(for configuration: MLXConfiguration, client: HubClient) -> Bool {
        guard let repoID = Repo.ID(rawValue: configuration.modelID) else {
            return false
        }
        return client.resolveCachedSnapshot(
            repo: repoID,
            revision: "main",
            matching: MLXDownloadSelection.modelFilePatterns
        ) != nil
    }

    private func withProgressReporting<T>(
        modelManager: ModelManager,
        modelID: String,
        operation: (@escaping @Sendable (Progress) -> Void) async throws -> T
    ) async throws -> T {
        let repoCacheDirectory = HuggingFaceCacheLayout.repoCacheDirectory(for: modelID)
        let reporter = MLXDownloadProgressReporter(
            modelManager: modelManager,
            modelID: modelID,
            minimumCompletedUnitCountProvider: {
                HuggingFaceCacheLayout.incompleteBlobBytes(in: repoCacheDirectory)
            }
        )
        let pollingTask = reporter.startPolling()
        defer { pollingTask.cancel() }

        return try await operation { progress in
            reporter.receive(progress)
        }
    }
}
