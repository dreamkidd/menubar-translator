import XCTest
@testable import Nib

@MainActor
final class AppModelModelDownloadTests: XCTestCase {
    func testInitRefreshesModelAvailability() async throws {
        let downloader = StubModelDownloader()
        _ = AppModel(
            intentEngine: StubIntentEngine(),
            modelDownloader: downloader
        )

        for _ in 0..<20 {
            if await downloader.refreshCallCount == 1 {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        let refreshCallCount = await downloader.refreshCallCount
        XCTAssertEqual(refreshCallCount, 1)
    }

    func testDownloadModelDelegatesToDownloaderAndClearsBusyState() async {
        let downloader = StubModelDownloader()
        let appModel = AppModel(
            intentEngine: StubIntentEngine(),
            modelDownloader: downloader
        )

        let task = appModel.downloadModel()
        XCTAssertTrue(appModel.isDownloadingModel)

        await task.value

        let downloadCallCount = await downloader.downloadCallCount
        XCTAssertEqual(downloadCallCount, 1)
        XCTAssertFalse(appModel.isDownloadingModel)
        XCTAssertNil(appModel.lastErrorMessage)
    }

    func testDownloadModelFailureStoresErrorAndClearsBusyState() async {
        let downloader = StubModelDownloader(error: DownloadError.failed)
        let appModel = AppModel(
            intentEngine: StubIntentEngine(),
            modelDownloader: downloader
        )

        let task = appModel.downloadModel()
        await task.value

        XCTAssertEqual(appModel.lastErrorMessage, "Download failed")
        XCTAssertFalse(appModel.isDownloadingModel)
    }
}

private actor StubModelDownloader: ModelDownloading {
    private(set) var downloadCallCount = 0
    private(set) var refreshCallCount = 0
    let error: Error?

    init(error: Error? = nil) {
        self.error = error
    }

    func downloadModel() async throws {
        downloadCallCount += 1
        if let error {
            throw error
        }
    }

    func refreshAvailability() async {
        refreshCallCount += 1
    }
}

private struct StubIntentEngine: IntentEngine {
    func execute(_ request: IntentRequest) async throws -> IntentResult {
        IntentResult(
            intent: request.intent,
            input: request.text,
            output: "ok",
            backendIdentifier: "stub",
            latencyMs: 1
        )
    }
}

private enum DownloadError: LocalizedError {
    case failed

    var errorDescription: String? {
        "Download failed"
    }
}
