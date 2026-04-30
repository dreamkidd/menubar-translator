import XCTest
@testable import MenubarTranslator

final class PillPositionerTests: XCTestCase {
    private let pillSize = CGSize(width: 420, height: 56)
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let margin: CGFloat = 20

    func testMouseInsideKeyWindowPlacesPillAtMouseRightBottom() {
        let mouse = CGPoint(x: 500, y: 500)
        let keyWindow = CGRect(x: 100, y: 100, width: 900, height: 700)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertEqual(frame.origin.x, mouse.x + margin)
        XCTAssertEqual(frame.origin.y, mouse.y - pillSize.height - margin)
        XCTAssertEqual(frame.size, pillSize)
    }

    func testMouseOutsideKeyWindowFallsBackToKeyWindowBottomCenter() {
        let mouse = CGPoint(x: 50, y: 50)
        let keyWindow = CGRect(x: 200, y: 200, width: 800, height: 600)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertEqual(frame.origin.x, keyWindow.midX - pillSize.width / 2)
        XCTAssertEqual(frame.origin.y, keyWindow.minY + margin)
    }

    func testNoKeyWindowFallsBackToScreenBottomCenter() {
        let mouse = CGPoint(x: 960, y: 540)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: nil,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertEqual(frame.origin.x, screen.midX - pillSize.width / 2)
        XCTAssertEqual(frame.origin.y, screen.minY + margin)
    }

    func testClampsRightEdgeWhenPillWouldOverflow() {
        let mouse = CGPoint(x: 1900, y: 500)
        let keyWindow = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertLessThanOrEqual(frame.maxX, screen.maxX - margin)
    }

    func testClampsLeftEdgeWhenPillWouldOverflow() {
        let mouse = CGPoint(x: 5, y: 500)
        let keyWindow = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertGreaterThanOrEqual(frame.origin.x, screen.minX + margin)
    }

    func testClampsBottomEdgeWhenPillWouldOverflow() {
        let mouse = CGPoint(x: 500, y: 10)
        let keyWindow = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertGreaterThanOrEqual(frame.origin.y, screen.minY + margin)
    }
}
