import XCTest

import HFAPI

@testable import Nib

final class MLXBackendTests: XCTestCase {
    @MainActor
    func testIdentifierIncludesModelID() {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(output: "ok"),
            modelManager: ModelManager()
        )

        XCTAssertEqual(backend.identifier, "mlx:mlx-community/gemma-4-e2b-it-4bit")
    }

    @MainActor
    func testInferReturnsLoaderOutput() async throws {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(output: "hello-output"),
            modelManager: ModelManager()
        )

        let result = try await backend.infer(
            InferencePrompt(
                systemMessage: "You are concise.",
                userMessage: "Rewrite this.",
                temperature: 0.2,
                maxOutputTokens: 64
            )
        )

        XCTAssertEqual(result.output, "hello-output")
        XCTAssertFalse(result.rawResponse.isEmpty)
    }

    @MainActor
    func testInferMapsLoaderFailureToInferenceError() async {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(error: MLXModelLoaderError.modelUnavailable("download failed")),
            modelManager: ModelManager()
        )

        do {
            _ = try await backend.infer(
                InferencePrompt(systemMessage: "s", userMessage: "u", temperature: 0.1, maxOutputTokens: 16)
            )
            XCTFail("expected throw")
        } catch let error as InferenceError {
            switch error {
            case .backendUnavailable, .failed:
                break
            default:
                XCTFail("unexpected error: \(error)")
            }
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testDownloadProgressUsesFractionCompletedForChildProgressUpdates() {
        let parent = Progress(totalUnitCount: 100)
        let child = Progress(totalUnitCount: 100, parent: parent, pendingUnitCount: 100)
        child.completedUnitCount = 25

        XCTAssertEqual(MLXDownloadProgress.fraction(for: parent), 0.25)
    }

    func testDownloadProgressCompletedBytesUsesFractionForChildProgressUpdates() {
        let parent = Progress(totalUnitCount: 100)
        let child = Progress(totalUnitCount: 100, parent: parent, pendingUnitCount: 100)
        child.completedUnitCount = 40

        XCTAssertEqual(MLXDownloadProgress.completedBytes(for: parent), 40)
    }

    func testDownloadProgressUsesCachedPartialBytesAsMinimumCompletedBytes() {
        let progress = Progress(totalUnitCount: 100)
        progress.completedUnitCount = 1

        XCTAssertEqual(
            MLXDownloadProgress.fraction(for: progress, minimumCompletedUnitCount: 42),
            0.42
        )
        XCTAssertEqual(
            MLXDownloadProgress.completedBytes(for: progress, minimumCompletedUnitCount: 42),
            42
        )
    }

    func testDownloadProgressClampsCachedPartialBytesToTotalBytes() {
        let progress = Progress(totalUnitCount: 100)
        progress.completedUnitCount = 1

        XCTAssertEqual(
            MLXDownloadProgress.fraction(for: progress, minimumCompletedUnitCount: 150),
            1
        )
    }

    @MainActor
    func testDownloadProgressReporterPollsProgressObjectBetweenCallbacks() async throws {
        let manager = ModelManager()
        manager.markDownloading(progress: 0)
        let reporter = MLXDownloadProgressReporter(
            modelManager: manager,
            modelID: "mlx-community/gemma-4-e2b-it-4bit",
            pollingIntervalNanoseconds: 10_000_000
        )
        let pollingTask = reporter.startPolling()
        defer { pollingTask.cancel() }

        let parent = Progress(totalUnitCount: 100)
        let child = Progress(totalUnitCount: 100, parent: parent, pendingUnitCount: 100)
        reporter.receive(parent)

        child.completedUnitCount = 40

        for _ in 0..<20 {
            if manager.downloadProgress == 0.4 {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(manager.downloadProgress, 0.4)
    }

    @MainActor
    func testDownloadProgressReporterDoesNotRegressBelowCachedPartialBytes() async throws {
        let manager = ModelManager()
        manager.markDownloading(progress: 0)
        let reporter = MLXDownloadProgressReporter(
            modelManager: manager,
            modelID: "mlx-community/gemma-4-e2b-it-4bit",
            minimumCompletedUnitCount: 42,
            pollingIntervalNanoseconds: 10_000_000
        )

        let progress = Progress(totalUnitCount: 100)
        progress.completedUnitCount = 1
        reporter.receive(progress)

        for _ in 0..<20 {
            if manager.downloadProgress == 0.42 {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(manager.downloadProgress, 0.42)
    }

    @MainActor
    func testDownloadProgressReporterPollsGrowingCachedPartialBytes() async throws {
        let manager = ModelManager()
        manager.markDownloading(progress: 0)
        var cachedPartialBytes: Int64 = 42
        let reporter = MLXDownloadProgressReporter(
            modelManager: manager,
            modelID: "mlx-community/gemma-4-e2b-it-4bit",
            minimumCompletedUnitCountProvider: {
                cachedPartialBytes
            },
            pollingIntervalNanoseconds: 10_000_000
        )
        let pollingTask = reporter.startPolling()
        defer { pollingTask.cancel() }

        let progress = Progress(totalUnitCount: 100)
        progress.completedUnitCount = 1
        reporter.receive(progress)
        cachedPartialBytes = 50

        for _ in 0..<20 {
            if manager.downloadProgress == 0.5 {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(manager.downloadProgress, 0.5)
    }

    @MainActor
    func testDownloadProgressReporterPrefersPersistedPartialBytes() async throws {
        let manager = ModelManager()
        manager.markDownloading(progress: 0)
        let reporter = MLXDownloadProgressReporter(
            modelManager: manager,
            modelID: "mlx-community/gemma-4-e2b-it-4bit",
            minimumCompletedUnitCountProvider: {
                42
            },
            pollingIntervalNanoseconds: 10_000_000
        )

        let progress = Progress(totalUnitCount: 100)
        progress.completedUnitCount = 75
        reporter.receive(progress)

        for _ in 0..<20 {
            if manager.downloadProgress == 0.42 {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(manager.downloadProgress, 0.42)
    }

    func testHuggingFaceCacheLayoutUsesHubCacheEnvironment() {
        let url = HuggingFaceCacheLayout.repoCacheDirectory(
            for: "mlx-community/gemma-4-e2b-it-4bit",
            environment: ["HUGGINGFACE_HUB_CACHE": "/tmp/hf-hub"],
            homeDirectory: URL(fileURLWithPath: "/Users/example")
        )

        XCTAssertEqual(
            url.path,
            "/tmp/hf-hub/models--mlx-community--gemma-4-e2b-it-4bit"
        )
    }

    func testHuggingFaceCacheLayoutUsesHFHomeEnvironment() {
        let url = HuggingFaceCacheLayout.repoCacheDirectory(
            for: "mlx-community/gemma-4-e2b-it-4bit",
            environment: ["HF_HOME": "/tmp/hf-home"],
            homeDirectory: URL(fileURLWithPath: "/Users/example")
        )

        XCTAssertEqual(
            url.path,
            "/tmp/hf-home/hub/models--mlx-community--gemma-4-e2b-it-4bit"
        )
    }

    func testHuggingFaceCacheLayoutCountsIncompleteBlobBytes() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let blobs = root.appendingPathComponent("blobs", isDirectory: true)
        try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        try Data(repeating: 0, count: 3).write(to: blobs.appendingPathComponent("a.incomplete"))
        try Data(repeating: 0, count: 5).write(to: blobs.appendingPathComponent("b.incomplete"))
        try Data(repeating: 0, count: 7).write(to: blobs.appendingPathComponent("complete-blob"))
        defer {
            try? FileManager.default.removeItem(at: root)
        }

        XCTAssertEqual(HuggingFaceCacheLayout.incompleteBlobBytes(in: root), 8)
    }

    func testDownloadSelectionUsesMLXModelFilePatterns() {
        XCTAssertEqual(
            MLXDownloadSelection.modelFilePatterns,
            ["*.safetensors", "*.json", "*.jinja"]
        )
    }

    func testProgressLogMessageIncludesRepoFileBytesAndPercent() {
        let message = ModelDownloadLogMessage.progress(
            modelID: "mlx-community/gemma-4-e2b-it-4bit",
            file: "model.safetensors",
            completedBytes: 711_863_721,
            totalBytes: 3_581_101_896
        )

        XCTAssertEqual(
            message,
            "model_download progress model=mlx-community/gemma-4-e2b-it-4bit file=model.safetensors bytes=711863721/3581101896 percent=19.88"
        )
    }

    func testDownloadErrorDescriptionRedactsSignedURLQuery() {
        let error = NSError(
            domain: NSURLErrorDomain,
            code: NSURLErrorTimedOut,
            userInfo: [
                NSLocalizedDescriptionKey: "The request timed out.",
                NSURLErrorFailingURLStringErrorKey: "https://cas-bridge.xethub.hf.co/xet-bridge-us/repo/model.safetensors?Signature=secret&Policy=policy&Key-Pair-Id=key"
            ]
        )

        let message = ModelDownloadLogMessage.errorDescription(for: error)

        XCTAssertTrue(message.contains("NSURLErrorDomain Code=-1001"))
        XCTAssertTrue(message.contains("The request timed out."))
        XCTAssertTrue(message.contains("url=https://cas-bridge.xethub.hf.co/xet-bridge-us/repo/model.safetensors"))
        XCTAssertFalse(message.contains("Signature"))
        XCTAssertFalse(message.contains("Policy"))
        XCTAssertFalse(message.contains("Key-Pair-Id"))
    }

    func testTimedOutDownloadErrorIsRetryableBeforeMaxAttempts() {
        let error = URLError(.timedOut)

        XCTAssertTrue(MLXDownloadRetryPolicy.shouldRetry(error, attempt: 1, maxAttempts: 120))
        XCTAssertFalse(MLXDownloadRetryPolicy.shouldRetry(error, attempt: 120, maxAttempts: 120))
    }

    func testDownloadRetryDelayUsesExponentialBackoffWithCap() {
        XCTAssertEqual(MLXDownloadRetryPolicy.delayNanoseconds(for: 1), 1_000_000_000)
        XCTAssertEqual(MLXDownloadRetryPolicy.delayNanoseconds(for: 4), 8_000_000_000)
        XCTAssertEqual(MLXDownloadRetryPolicy.delayNanoseconds(for: 20), 300_000_000_000)
    }

    func testHubDownloaderReturnsCachedSnapshotWithoutNetworkWhenUseLatestIsFalse() async throws {
        let cachedURL = URL(fileURLWithPath: "/tmp/cached-model")
        let client = StubSnapshotClient(cachedSnapshotURL: cachedURL)
        let downloader = MLXHubDownloader(snapshotClient: client)

        let url = try await downloader.download(
            id: "mlx-community/gemma-4-e2b-it-4bit",
            revision: "main",
            matching: ["*.safetensors", "*.json"],
            useLatest: false,
            progressHandler: { _ in }
        )

        XCTAssertEqual(url, cachedURL)
        XCTAssertEqual(client.downloadSnapshotCallCount, 0)
    }

    func testHubDownloaderUsesSnapshotAPIWhenCacheMisses() async throws {
        let downloadedURL = URL(fileURLWithPath: "/tmp/downloaded-model")
        let client = StubSnapshotClient(downloadedSnapshotURL: downloadedURL)
        let downloader = MLXHubDownloader(snapshotClient: client)
        var progressFractions: [Double] = []

        let url = try await downloader.download(
            id: "mlx-community/gemma-4-e2b-it-4bit",
            revision: "main",
            matching: ["*.safetensors", "*.json"],
            useLatest: false,
            progressHandler: { progress in
                progressFractions.append(progress.fractionCompleted)
            }
        )

        XCTAssertEqual(url, downloadedURL)
        XCTAssertEqual(client.downloadSnapshotCallCount, 1)
        XCTAssertEqual(client.downloadedRevision, "main")
        XCTAssertEqual(client.downloadedPatterns, ["*.safetensors", "*.json"])
        XCTAssertEqual(client.downloadedMaxConcurrent, 1)
        XCTAssertEqual(progressFractions, [1])
    }

    func testHubDownloaderRetriesTransientSnapshotFailureAndReportsRetry() async throws {
        let downloadedURL = URL(fileURLWithPath: "/tmp/downloaded-model")
        let client = StubSnapshotClient(
            downloadedSnapshotURL: downloadedURL,
            failuresBeforeSuccess: [URLError(.networkConnectionLost)]
        )
        let downloader = MLXHubDownloader(
            snapshotClient: client,
            sleep: { _ in }
        )
        var retryAttempts: [Int] = []

        let url = try await downloader.downloadResilientSnapshot(
            id: "mlx-community/gemma-4-e2b-it-4bit",
            revision: "main",
            matching: ["*.safetensors", "*.json"],
            useLatest: true,
            retryHandler: { attempt, _, _ in
                retryAttempts.append(attempt)
            },
            progressHandler: { _ in }
        )

        XCTAssertEqual(url, downloadedURL)
        XCTAssertEqual(client.downloadSnapshotCallCount, 2)
        XCTAssertEqual(retryAttempts, [2])
    }

    func testHubDownloaderUseLatestBypassesCachedSnapshot() async throws {
        let cachedURL = URL(fileURLWithPath: "/tmp/cached-model")
        let downloadedURL = URL(fileURLWithPath: "/tmp/downloaded-model")
        let client = StubSnapshotClient(
            cachedSnapshotURL: cachedURL,
            downloadedSnapshotURL: downloadedURL
        )
        let downloader = MLXHubDownloader(snapshotClient: client)

        let url = try await downloader.download(
            id: "mlx-community/gemma-4-e2b-it-4bit",
            revision: "main",
            matching: ["*.safetensors", "*.json"],
            useLatest: true,
            progressHandler: { _ in }
        )

        XCTAssertEqual(url, downloadedURL)
        XCTAssertEqual(client.downloadSnapshotCallCount, 1)
    }
}

private struct StubMLXModelLoader: MLXModelLoading {
    let output: String?
    let error: MLXModelLoaderError?

    init(output: String) {
        self.output = output
        self.error = nil
    }

    init(error: MLXModelLoaderError) {
        self.output = nil
        self.error = error
    }

    func refreshAvailability(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async {}

    func downloadModel(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws {
        if let error {
            throw error
        }
    }

    func responseGenerator(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> MLXResponseGenerator {
        if let error {
            throw error
        }

        return MLXResponseGenerator { _, _, _, _ in
            output ?? ""
        }
    }
}

private final class StubSnapshotClient: MLXHubSnapshotClient, @unchecked Sendable {
    let cachedSnapshotURL: URL?
    let downloadedSnapshotURL: URL
    var failuresBeforeSuccess: [Error]
    private(set) var downloadSnapshotCallCount = 0
    private(set) var downloadedRevision: String?
    private(set) var downloadedPatterns: [String]?
    private(set) var downloadedMaxConcurrent: Int?

    init(
        cachedSnapshotURL: URL? = nil,
        downloadedSnapshotURL: URL = URL(fileURLWithPath: "/tmp/downloaded"),
        failuresBeforeSuccess: [Error] = []
    ) {
        self.cachedSnapshotURL = cachedSnapshotURL
        self.downloadedSnapshotURL = downloadedSnapshotURL
        self.failuresBeforeSuccess = failuresBeforeSuccess
    }

    func cachedSnapshot(
        repo: Repo.ID,
        revision: String,
        matching patterns: [String]
    ) -> URL? {
        cachedSnapshotURL
    }

    func downloadSnapshot(
        repo: Repo.ID,
        revision: String,
        matching patterns: [String],
        maxConcurrent: Int,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        downloadSnapshotCallCount += 1
        downloadedRevision = revision
        downloadedPatterns = patterns
        downloadedMaxConcurrent = maxConcurrent

        if !failuresBeforeSuccess.isEmpty {
            throw failuresBeforeSuccess.removeFirst()
        }

        let progress = Progress(totalUnitCount: 1)
        progress.completedUnitCount = 1
        progressHandler(progress)

        return downloadedSnapshotURL
    }
}
