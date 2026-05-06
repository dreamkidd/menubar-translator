import XCTest
@testable import Nib

final class IntentEnumsTests: XCTestCase {
    func testIntentHasSixCases() {
        XCTAssertEqual(Intent.allCases.count, 6)
        XCTAssertTrue(Intent.allCases.contains(.translate))
        XCTAssertTrue(Intent.allCases.contains(.polish))
        XCTAssertTrue(Intent.allCases.contains(.formalize))
        XCTAssertTrue(Intent.allCases.contains(.shorter))
        XCTAssertTrue(Intent.allCases.contains(.keyPoint))
        XCTAssertTrue(Intent.allCases.contains(.long))
    }

    func testCaptureSourceMigratesTranslationSourceType() {
        XCTAssertEqual(CaptureSource.manualInput.rawValue, "manualInput")
        XCTAssertEqual(CaptureSource.clipboard.rawValue, "clipboard")
        XCTAssertEqual(CaptureSource.selection.rawValue, "selection")
    }

    func testDeliveryModeRawValues() {
        XCTAssertEqual(IntentDeliveryMode.replaceSelection.rawValue, "replaceSelection")
        XCTAssertEqual(IntentDeliveryMode.insertAtCursor.rawValue, "insertAtCursor")
        XCTAssertEqual(IntentDeliveryMode.copyToClipboard.rawValue, "copyToClipboard")
    }

    func testIntentCompactDisplayNamesStayShortAndDistinct() {
        XCTAssertEqual(Intent.translate.compactDisplayName, "Tr")
        XCTAssertEqual(Intent.polish.compactDisplayName, "Po")
        XCTAssertEqual(Intent.formalize.compactDisplayName, "Fo")
        XCTAssertEqual(Intent.shorter.compactDisplayName, "Sh")
        XCTAssertEqual(Intent.keyPoint.compactDisplayName, "KP")
        XCTAssertEqual(Intent.long.compactDisplayName, "Lo")
    }
}
