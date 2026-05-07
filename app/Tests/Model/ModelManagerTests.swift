import XCTest
@testable import Nib

@MainActor
final class ModelManagerTests: XCTestCase {
    func testStartsIdle() {
        XCTAssertEqual(ModelManager().status, .idle)
    }

    func testTransitionsThroughPreparingStates() {
        let manager = ModelManager()

        manager.markDownloading()
        XCTAssertEqual(manager.status, .downloading)

        manager.markLoading()
        XCTAssertEqual(manager.status, .loading)

        manager.markReady()
        XCTAssertEqual(manager.status, .ready)
    }

    func testMarksUnavailableWithReason() {
        let manager = ModelManager()

        manager.markUnavailable(reason: "Missing Hugging Face token")

        XCTAssertEqual(manager.status, .unavailable(reason: "Missing Hugging Face token"))
    }
}
