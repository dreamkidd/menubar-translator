import XCTest
@testable import Nib

@MainActor
final class TranslationModelDownloaderTests: XCTestCase {
    func testRefreshAvailabilityMarksReadyWhenPackageFilesExist() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let package = TranslationModelPackage.chineseToEnglishCoreML(rootDirectory: root)
        try createPackageFiles(for: package)
        let manager = TranslationModelManager()
        let downloader = CoreMLTranslationModelDownloader(
            package: package,
            manager: manager,
            fileDownloader: StubTranslationModelFileDownloader()
        )

        await downloader.refreshAvailability()

        XCTAssertEqual(manager.status, .ready)
        XCTAssertNil(manager.downloadProgress)
    }

    func testDownloadModelDownloadsMissingFilesAndMarksReady() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let package = TranslationModelPackage.chineseToEnglishCoreML(rootDirectory: root)
        let fileDownloader = StubTranslationModelFileDownloader()
        let manager = TranslationModelManager()
        let downloader = CoreMLTranslationModelDownloader(
            package: package,
            manager: manager,
            fileDownloader: fileDownloader
        )

        try await downloader.downloadModel()

        XCTAssertEqual(manager.status, .ready)
        XCTAssertNil(manager.downloadProgress)
        let downloadedPaths = await fileDownloader.destinationPaths
        XCTAssertEqual(Set(downloadedPaths), Set(package.assets.map(\.localURL.path)))
        for asset in package.assets {
            XCTAssertTrue(FileManager.default.fileExists(atPath: asset.localURL.path))
        }
    }

    func testDownloadModelSkipsExistingFiles() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let package = TranslationModelPackage.chineseToEnglishCoreML(rootDirectory: root)
        let existingAsset = try XCTUnwrap(package.assets.first)
        try FileManager.default.createDirectory(
            at: existingAsset.localURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("existing".utf8).write(to: existingAsset.localURL)

        let fileDownloader = StubTranslationModelFileDownloader()
        let manager = TranslationModelManager()
        let downloader = CoreMLTranslationModelDownloader(
            package: package,
            manager: manager,
            fileDownloader: fileDownloader
        )

        try await downloader.downloadModel()

        let downloadedPaths = await fileDownloader.destinationPaths
        XCTAssertFalse(downloadedPaths.contains(existingAsset.localURL.path))
        XCTAssertEqual(downloadedPaths.count, package.assets.count - 1)
        XCTAssertEqual(manager.status, .ready)
    }

    func testDownloadModelFailureMarksUnavailableAndRethrows() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let package = TranslationModelPackage.chineseToEnglishCoreML(rootDirectory: root)
        let manager = TranslationModelManager()
        let downloader = CoreMLTranslationModelDownloader(
            package: package,
            manager: manager,
            fileDownloader: StubTranslationModelFileDownloader(error: DownloadFailure.failed)
        )

        do {
            try await downloader.downloadModel()
            XCTFail("expected download failure")
        } catch DownloadFailure.failed {
            XCTAssertEqual(manager.status, .unavailable(reason: "Download failed"))
            XCTAssertNil(manager.downloadProgress)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testURLSessionFileDownloaderResumesPartialDownload() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let destinationURL = root.appendingPathComponent("model.bin")
        let partialURL = destinationURL.appendingPathExtension("partial")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("hello ".utf8).write(to: partialURL)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PartialDownloadURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        PartialDownloadURLProtocol.reset()
        PartialDownloadURLProtocol.responseStatusCode = 206
        PartialDownloadURLProtocol.responseBody = Data("world".utf8)

        let downloader = URLSessionTranslationModelFileDownloader(session: session)

        try await downloader.download(
            from: try XCTUnwrap(URL(string: "https://example.com/model.bin")),
            to: destinationURL
        )

        XCTAssertEqual(PartialDownloadURLProtocol.lastRangeHeader, "bytes=6-")
        XCTAssertEqual(try String(contentsOf: destinationURL, encoding: .utf8), "hello world")
        XCTAssertFalse(FileManager.default.fileExists(atPath: partialURL.path))
    }

    private func createPackageFiles(for package: TranslationModelPackage) throws {
        for asset in package.assets {
            try FileManager.default.createDirectory(
                at: asset.localURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("ok".utf8).write(to: asset.localURL)
        }
    }
}

private final class PartialDownloadURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responseStatusCode = 200
    nonisolated(unsafe) static var responseBody = Data()
    nonisolated(unsafe) static var lastRangeHeader: String?

    static func reset() {
        responseStatusCode = 200
        responseBody = Data()
        lastRangeHeader = nil
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lastRangeHeader = request.value(forHTTPHeaderField: "Range")
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: Self.responseStatusCode,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseBody)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private actor StubTranslationModelFileDownloader: TranslationModelFileDownloading {
    private(set) var destinationPaths: [String] = []
    let error: Error?

    init(error: Error? = nil) {
        self.error = error
    }

    func download(from remoteURL: URL, to localURL: URL) async throws {
        if let error {
            throw error
        }
        try FileManager.default.createDirectory(
            at: localURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(remoteURL.absoluteString.utf8).write(to: localURL)
        destinationPaths.append(localURL.path)
    }
}

private enum DownloadFailure: LocalizedError {
    case failed

    var errorDescription: String? {
        "Download failed"
    }
}
