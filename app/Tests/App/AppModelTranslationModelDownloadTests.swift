import XCTest
@testable import Nib

@MainActor
final class AppModelTranslationModelDownloadTests: XCTestCase {
    func testInitRefreshesTranslationModelAvailability() async throws {
        let downloader = StubTranslationModelDownloader()
        _ = AppModel(
            intentEngine: StubTranslationIntentEngine(),
            translationModelDownloader: downloader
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

    func testDownloadTranslationModelDelegatesToDownloaderAndClearsBusyState() async {
        let downloader = StubTranslationModelDownloader()
        let appModel = AppModel(
            intentEngine: StubTranslationIntentEngine(),
            translationModelDownloader: downloader
        )

        let task = appModel.downloadTranslationModel()
        XCTAssertTrue(appModel.isDownloadingTranslationModel)

        await task.value

        let downloadCallCount = await downloader.downloadCallCount
        XCTAssertEqual(downloadCallCount, 1)
        XCTAssertFalse(appModel.isDownloadingTranslationModel)
        XCTAssertNil(appModel.lastErrorMessage)
    }

    func testDownloadTranslationModelFailureStoresErrorAndClearsBusyState() async {
        let downloader = StubTranslationModelDownloader(error: TranslationDownloadError.failed)
        let appModel = AppModel(
            intentEngine: StubTranslationIntentEngine(),
            translationModelDownloader: downloader
        )

        let task = appModel.downloadTranslationModel()
        await task.value

        XCTAssertEqual(appModel.lastErrorMessage, "Translation download failed")
        XCTAssertFalse(appModel.isDownloadingTranslationModel)
    }
}

private actor StubTranslationModelDownloader: TranslationModelDownloading {
    private(set) var downloadCallCount = 0
    private(set) var refreshCallCount = 0
    let error: Error?

    init(error: Error? = nil) {
        self.error = error
    }

    func refreshAvailability() async {
        refreshCallCount += 1
    }

    func downloadModel() async throws {
        downloadCallCount += 1
        if let error {
            throw error
        }
    }
}

private struct StubTranslationIntentEngine: IntentEngine {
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

private enum TranslationDownloadError: LocalizedError {
    case failed

    var errorDescription: String? {
        "Translation download failed"
    }
}
