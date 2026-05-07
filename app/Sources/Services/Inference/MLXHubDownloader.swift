import Darwin
import Foundation

import HFAPI
import MLXLMCommon

struct MLXHubDownloader: Downloader {
    private let client: HubClient

    init(client: HubClient) {
        self.client = client
    }

    func download(
        id: String,
        revision: String?,
        matching patterns: [String],
        useLatest: Bool,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        guard let repoID = Repo.ID(rawValue: id) else {
            throw MLXHubDownloaderError.invalidRepositoryID(id)
        }

        let requestedRevision = revision ?? "main"
        let model = try await client.getModel(
            repoID,
            revision: requestedRevision,
            filesMetadata: true
        )
        let resolvedRevision = model.sha ?? requestedRevision

        let siblings: [Model.SiblingInfo] = model.siblings ?? []
        let entries = siblings.filter { sibling in
            patterns.isEmpty || patterns.contains { fnmatch($0, sibling.relativeFilename, 0) == 0 }
        }
        guard !entries.isEmpty else {
            throw MLXHubDownloaderError.noMatchingFiles(id: id, patterns: patterns)
        }

        let snapshotDirectory = makeSnapshotDirectory(repoID: repoID, revision: resolvedRevision)
        try FileManager.default.createDirectory(
            at: snapshotDirectory,
            withIntermediateDirectories: true
        )

        let totalBytes = entries.reduce(Int64(0)) { partial, sibling in
            partial + Int64(sibling.size ?? 1)
        }
        let totalProgress = Progress(totalUnitCount: totalBytes)
        progressHandler(totalProgress)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for sibling in entries {
                let pendingUnitCount = Int64(sibling.size ?? 1)
                let fileProgress = Progress(
                    totalUnitCount: pendingUnitCount,
                    parent: totalProgress,
                    pendingUnitCount: pendingUnitCount
                )

                group.addTask {
                    _ = try await client.downloadFile(
                        at: sibling.relativeFilename,
                        from: repoID,
                        revision: resolvedRevision,
                        to: snapshotDirectory,
                        cachePolicy: useLatest ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy,
                        progress: fileProgress,
                        transport: .lfs,
                        expectedSize: sibling.size
                    )
                    fileProgress.completedUnitCount = fileProgress.totalUnitCount
                }
            }

            for try await _ in group {
                progressHandler(totalProgress)
            }
        }

        return snapshotDirectory
    }

    private func makeSnapshotDirectory(repoID: Repo.ID, revision: String) -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("NibMLXSnapshots", isDirectory: true)
            .appendingPathComponent(repoID.namespace, isDirectory: true)
            .appendingPathComponent(repoID.name, isDirectory: true)

        return base.appendingPathComponent(revision, isDirectory: true)
    }
}

enum MLXHubDownloaderError: LocalizedError {
    case invalidRepositoryID(String)
    case noMatchingFiles(id: String, patterns: [String])

    var errorDescription: String? {
        switch self {
        case .invalidRepositoryID(let id):
            return "Invalid Hugging Face repository ID: \(id)"
        case .noMatchingFiles(let id, let patterns):
            return "No files matched \(patterns.joined(separator: ", ")) in \(id)"
        }
    }
}
