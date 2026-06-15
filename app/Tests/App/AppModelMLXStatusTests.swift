import XCTest
@testable import Nib

@MainActor
final class AppModelMLXStatusTests: XCTestCase {
    func testDownloadingStatusUsesUserVisibleCopy() {
        let manager = ModelManager()
        manager.markDownloading()

        XCTAssertEqual(manager.status.description, "Downloading model...")
    }

    func testRetryingDownloadStatusUsesUserVisibleCopy() {
        let manager = ModelManager()
        manager.markRetryingDownload(reason: "The network connection was lost.")

        XCTAssertEqual(manager.status.description, "Retrying download: The network connection was lost.")
    }
}
