import XCTest
@testable import Nib

@MainActor
final class ModelManagerTests: XCTestCase {
    func testStartsIdle() {
        XCTAssertEqual(ModelManager().status, .idle)
    }

    func testTransitionsThroughPreparingStates() {
        let manager = ModelManager()

        manager.markChecking()
        XCTAssertEqual(manager.status, .checking)

        manager.markDownloading()
        XCTAssertEqual(manager.status, .downloading)
        XCTAssertNil(manager.downloadProgress)

        manager.markDownloaded()
        XCTAssertEqual(manager.status, .downloaded)

        manager.markLoading()
        XCTAssertEqual(manager.status, .loading)

        manager.markReady()
        XCTAssertEqual(manager.status, .ready)

        manager.markIdle()
        XCTAssertEqual(manager.status, .idle)
    }

    func testMarksUnavailableWithReason() {
        let manager = ModelManager()

        manager.markUnavailable(reason: "Missing Hugging Face token")

        XCTAssertEqual(manager.status, .unavailable(reason: "Missing Hugging Face token"))
    }

    func testTracksAndClearsDownloadProgress() {
        let manager = ModelManager()

        manager.markDownloading(progress: 0)
        XCTAssertEqual(manager.status, .downloading)
        XCTAssertEqual(manager.downloadProgress, 0)

        manager.updateDownloadProgress(0.5)
        XCTAssertEqual(manager.downloadProgress, 0.5)

        manager.markDownloaded()
        XCTAssertNil(manager.downloadProgress)
    }

    func testClearsDownloadProgressOnFailure() {
        let manager = ModelManager()

        manager.markDownloading(progress: 0.75)
        manager.markUnavailable(reason: "network reset")

        XCTAssertNil(manager.downloadProgress)
    }
}
