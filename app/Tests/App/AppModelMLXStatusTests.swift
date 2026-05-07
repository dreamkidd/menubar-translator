import XCTest
@testable import Nib

@MainActor
final class AppModelMLXStatusTests: XCTestCase {
    func testDownloadingStatusUsesUserVisibleCopy() {
        let manager = ModelManager()
        manager.markDownloading()

        XCTAssertEqual(manager.status.description, "Downloading model...")
    }
}
