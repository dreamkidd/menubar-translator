import Foundation

protocol TranslationModelDownloading: Sendable {
    func refreshAvailability() async
    func downloadModel() async throws
}

protocol TranslationModelFileDownloading: Sendable {
    func download(from remoteURL: URL, to localURL: URL) async throws
}

struct TranslationModelAsset: Sendable, Equatable {
    let remoteURL: URL
    let localURL: URL
}

struct TranslationModelPackage: Sendable, Equatable {
    let id: String
    let repoID: String
    let revision: String
    let rootDirectory: URL
    let assets: [TranslationModelAsset]

    static func chineseToEnglishCoreML(
        rootDirectory: URL = CoreMLMTBackend.defaultModelRootDirectory()
            .appendingPathComponent("opus-mul-en", isDirectory: true),
        revision: String = "main"
    ) -> TranslationModelPackage {
        let repoID = "aoiandroid/opus-mt-mul-en-big-coreml"
        let relativePaths = [
            "OpusMT_Decoder_128.mlpackage/Data/com.apple.CoreML/model.mlmodel",
            "OpusMT_Decoder_128.mlpackage/Data/com.apple.CoreML/weights/weight.bin",
            "OpusMT_Decoder_128.mlpackage/Manifest.json",
            "OpusMT_Encoder_128.mlpackage/Data/com.apple.CoreML/model.mlmodel",
            "OpusMT_Encoder_128.mlpackage/Data/com.apple.CoreML/weights/weight.bin",
            "OpusMT_Encoder_128.mlpackage/Manifest.json",
            "tokenizer/config.json",
            "tokenizer/generation_config.json",
            "tokenizer/source.spm",
            "tokenizer/special_tokens_map.json",
            "tokenizer/target.spm",
            "tokenizer/tokenizer_config.json",
            "tokenizer/vocab.json"
        ]
        let baseURLString = "https://huggingface.co/\(repoID)/resolve/\(revision)"
        let assets = relativePaths.map { relativePath in
            TranslationModelAsset(
                remoteURL: URL(string: "\(baseURLString)/\(relativePath)?download=1")!,
                localURL: rootDirectory.appendingPathComponent(relativePath)
            )
        }

        return TranslationModelPackage(
            id: "opus-mul-en-big-coreml",
            repoID: repoID,
            revision: revision,
            rootDirectory: rootDirectory,
            assets: assets
        )
    }

    func isInstalled(fileManager: FileManager = .default) -> Bool {
        assets.allSatisfy { asset in
            guard fileManager.fileExists(atPath: asset.localURL.path) else {
                return false
            }
            let attributes = try? fileManager.attributesOfItem(atPath: asset.localURL.path)
            let size = attributes?[.size] as? NSNumber
            return (size?.int64Value ?? 0) > 0
        }
    }
}

struct CoreMLTranslationModelDownloader: TranslationModelDownloading {
    let package: TranslationModelPackage
    let manager: TranslationModelManager
    let fileDownloader: any TranslationModelFileDownloading

    init(
        package: TranslationModelPackage = .chineseToEnglishCoreML(),
        manager: TranslationModelManager,
        fileDownloader: any TranslationModelFileDownloading = URLSessionTranslationModelFileDownloader()
    ) {
        self.package = package
        self.manager = manager
        self.fileDownloader = fileDownloader
    }

    func refreshAvailability() async {
        await MainActor.run {
            manager.markChecking()
        }

        if package.isInstalled() {
            await MainActor.run {
                manager.markReady()
            }
        } else {
            await MainActor.run {
                manager.markUnavailable(reason: "Chinese-to-English Core ML package is not installed.")
            }
        }
    }

    func downloadModel() async throws {
        await MainActor.run {
            manager.markDownloading(progress: 0)
        }

        do {
            let totalCount = package.assets.count
            var completedCount = 0

            for asset in package.assets {
                if packageFileExists(asset.localURL) {
                    completedCount += 1
                    await updateProgress(completedCount: completedCount, totalCount: totalCount)
                    continue
                }

                try FileManager.default.createDirectory(
                    at: asset.localURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try await fileDownloader.download(from: asset.remoteURL, to: asset.localURL)
                completedCount += 1
                await updateProgress(completedCount: completedCount, totalCount: totalCount)
            }

            await MainActor.run {
                manager.markReady()
            }
        } catch {
            await MainActor.run {
                manager.markUnavailable(
                    reason: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                )
            }
            throw error
        }
    }

    private func packageFileExists(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return false
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = attributes?[.size] as? NSNumber
        return (size?.int64Value ?? 0) > 0
    }

    private func updateProgress(completedCount: Int, totalCount: Int) async {
        guard totalCount > 0 else {
            return
        }
        await MainActor.run {
            manager.updateDownloadProgress(Double(completedCount) / Double(totalCount))
        }
    }
}

struct URLSessionTranslationModelFileDownloader: TranslationModelFileDownloading {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func download(from remoteURL: URL, to localURL: URL) async throws {
        let partialURL = localURL.appendingPathExtension("partial")
        let partialSize = fileSize(at: partialURL)
        var request = URLRequest(url: remoteURL)
        if partialSize > 0 {
            request.setValue("bytes=\(partialSize)-", forHTTPHeaderField: "Range")
        }

        let (temporaryURL, response) = try await session.download(for: request)
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw TranslationModelDownloadError.httpStatus(httpResponse.statusCode)
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: localURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        if let httpResponse = response as? HTTPURLResponse,
           httpResponse.statusCode == 206,
           partialSize > 0 {
            try appendFileContents(from: temporaryURL, to: partialURL)
            try moveDownloadedFile(from: partialURL, to: localURL)
            return
        }

        if fileManager.fileExists(atPath: partialURL.path) {
            try fileManager.removeItem(at: partialURL)
        }
        try moveDownloadedFile(from: temporaryURL, to: localURL)
    }

    private func fileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = attributes?[.size] as? NSNumber
        return size?.int64Value ?? 0
    }

    private func appendFileContents(from sourceURL: URL, to destinationURL: URL) throws {
        let sourceHandle = try FileHandle(forReadingFrom: sourceURL)
        defer {
            try? sourceHandle.close()
            try? FileManager.default.removeItem(at: sourceURL)
        }

        let destinationHandle = try FileHandle(forWritingTo: destinationURL)
        defer { try? destinationHandle.close() }
        try destinationHandle.seekToEnd()

        while autoreleasepool(invoking: {
            let chunk = sourceHandle.readData(ofLength: 1024 * 1024)
            guard !chunk.isEmpty else {
                return false
            }
            destinationHandle.write(chunk)
            return true
        }) {}
    }

    private func moveDownloadedFile(from sourceURL: URL, to localURL: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: localURL.path) {
            try fileManager.removeItem(at: localURL)
        }
        try fileManager.moveItem(at: sourceURL, to: localURL)
    }
}

enum TranslationModelDownloadError: LocalizedError, Equatable {
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let statusCode):
            return "Translation model download failed with HTTP status \(statusCode)."
        }
    }
}
