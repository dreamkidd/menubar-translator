import Foundation

import HFAPI
import MLXLMCommon

protocol MLXHubSnapshotClient: Sendable {
    func cachedSnapshot(
        repo: Repo.ID,
        revision: String,
        matching patterns: [String]
    ) -> URL?

    func downloadSnapshot(
        repo: Repo.ID,
        revision: String,
        matching patterns: [String],
        maxConcurrent: Int,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL
}

extension HubClient: MLXHubSnapshotClient {
    func cachedSnapshot(
        repo: Repo.ID,
        revision: String,
        matching patterns: [String]
    ) -> URL? {
        resolveCachedSnapshot(
            repo: repo,
            revision: revision,
            matching: patterns
        )
    }

    func downloadSnapshot(
        repo: Repo.ID,
        revision: String,
        matching patterns: [String],
        maxConcurrent: Int,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        try await downloadSnapshot(
            of: repo,
            revision: revision,
            matching: patterns,
            maxConcurrent: maxConcurrent,
            progressHandler: progressHandler
        )
    }
}

enum MLXDownloadRetryPolicy {
    static let maxAttempts = 120
    static let maxConcurrentDownloads = 1
    static let maxDelayNanoseconds: UInt64 = 300_000_000_000

    static func shouldRetry(
        _ error: Error,
        attempt: Int,
        maxAttempts: Int = Self.maxAttempts
    ) -> Bool {
        guard attempt < maxAttempts else {
            return false
        }

        guard let code = urlErrorCode(from: error) else {
            return false
        }

        return transientURLErrorCodes.contains(code)
    }

    static func delayNanoseconds(for attempt: Int) -> UInt64 {
        let boundedExponent = max(attempt - 1, 0)
        if boundedExponent >= 9 {
            return maxDelayNanoseconds
        }
        let seconds = UInt64(1 << boundedExponent)
        return min(seconds * 1_000_000_000, maxDelayNanoseconds)
    }

    private static let transientURLErrorCodes: Set<URLError.Code> = [
        .timedOut,
        .cannotFindHost,
        .cannotConnectToHost,
        .networkConnectionLost,
        .dnsLookupFailed,
        .notConnectedToInternet,
        .secureConnectionFailed,
        .internationalRoamingOff,
        .callIsActive,
        .dataNotAllowed
    ]

    private static func urlErrorCode(from error: Error) -> URLError.Code? {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return URLError.Code(rawValue: nsError.code)
        }

        if let underlyingError = nsError.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlyingError.domain == NSURLErrorDomain {
            return URLError.Code(rawValue: underlyingError.code)
        }

        return nil
    }
}

struct MLXHubDownloader: Downloader {
    let snapshotClient: any MLXHubSnapshotClient
    private let sleep: @Sendable (UInt64) async throws -> Void

    init(
        client: HubClient,
        sleep: @escaping @Sendable (UInt64) async throws -> Void = { nanoseconds in
            try await Task.sleep(nanoseconds: nanoseconds)
        }
    ) {
        self.snapshotClient = client
        self.sleep = sleep
    }

    init(
        snapshotClient: any MLXHubSnapshotClient,
        sleep: @escaping @Sendable (UInt64) async throws -> Void = { nanoseconds in
            try await Task.sleep(nanoseconds: nanoseconds)
        }
    ) {
        self.snapshotClient = snapshotClient
        self.sleep = sleep
    }

    func download(
        id: String,
        revision: String?,
        matching patterns: [String],
        useLatest: Bool,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        try await downloadResilientSnapshot(
            id: id,
            revision: revision,
            matching: patterns,
            useLatest: useLatest,
            retryHandler: nil,
            progressHandler: progressHandler
        )
    }

    func downloadResilientSnapshot(
        id: String,
        revision: String?,
        matching patterns: [String],
        useLatest: Bool,
        retryHandler: (@Sendable (Int, UInt64, Error) async -> Void)?,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        guard let repoID = Repo.ID(rawValue: id) else {
            throw MLXModelLoaderError.modelUnavailable("Invalid Hugging Face repository ID: \(id)")
        }

        let revision = revision ?? "main"
        if !useLatest,
           let cached = snapshotClient.cachedSnapshot(
               repo: repoID,
               revision: revision,
               matching: patterns
           ) {
            ModelDownloadDiagnostics.info(
                ModelDownloadLogMessage.event(
                    "snapshot_cache_hit",
                    modelID: id,
                    detail: "revision=\(revision)"
                )
            )
            return cached
        }

        ModelDownloadDiagnostics.info(
            ModelDownloadLogMessage.event(
                "snapshot_download_begin",
                modelID: id,
                detail: "revision=\(revision) patterns=\(patterns.joined(separator: ",")) maxConcurrent=\(MLXDownloadRetryPolicy.maxConcurrentDownloads)"
            )
        )
        let snapshotRoot = try await downloadSnapshotWithRetry(
            repo: repoID,
            modelID: id,
            revision: revision,
            matching: patterns,
            maxConcurrent: MLXDownloadRetryPolicy.maxConcurrentDownloads,
            retryHandler: retryHandler,
            progressHandler: progressHandler
        )
        ModelDownloadDiagnostics.info(
            ModelDownloadLogMessage.event(
                "snapshot_download_finished",
                modelID: id,
                detail: "path=\(snapshotRoot.path)"
            )
        )
        return snapshotRoot
    }

    private func downloadSnapshotWithRetry(
        repo: Repo.ID,
        modelID: String,
        revision: String,
        matching patterns: [String],
        maxConcurrent: Int,
        retryHandler: (@Sendable (Int, UInt64, Error) async -> Void)?,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        var attempt = 1
        while true {
            do {
                return try await snapshotClient.downloadSnapshot(
                    repo: repo,
                    revision: revision,
                    matching: patterns,
                    maxConcurrent: maxConcurrent,
                    progressHandler: progressHandler
                )
            } catch {
                let errorDescription = ModelDownloadLogMessage.errorDescription(for: error)
                if MLXDownloadRetryPolicy.shouldRetry(error, attempt: attempt) {
                    let delay = MLXDownloadRetryPolicy.delayNanoseconds(for: attempt)
                    ModelDownloadDiagnostics.error(
                        ModelDownloadLogMessage.event(
                            "snapshot_retry",
                            modelID: modelID,
                            detail: "attempt=\(attempt + 1)/\(MLXDownloadRetryPolicy.maxAttempts) delayNanoseconds=\(delay) error=\(errorDescription)"
                        )
                    )
                    await retryHandler?(attempt + 1, delay, error)
                    try await sleep(delay)
                    attempt += 1
                    continue
                }
                throw error
            }
        }
    }
}
