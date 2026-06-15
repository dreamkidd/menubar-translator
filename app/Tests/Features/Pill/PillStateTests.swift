import XCTest
@testable import Nib

final class PillStateTests: XCTestCase {
    func testIdleIsInitial() {
        let state = PillState.idle
        XCTAssertEqual(state, .idle)
    }

    func testDescriptionProvidesLabel() {
        XCTAssertEqual(PillState.listening.label, "Listening…")
        XCTAssertEqual(PillState.thinking.label, "Thinking…")
        XCTAssertEqual(PillState.downloading.label, "Downloading model…")
        XCTAssertEqual(PillState.loading.label, "Loading model…")
        XCTAssertEqual(PillState.ready(preview: "ok").label, "ok")
        XCTAssertEqual(PillState.error("Oops").label, "Oops")
    }

    func testIsTerminalOnlyForReadyAndError() {
        XCTAssertFalse(PillState.idle.isTerminal)
        XCTAssertFalse(PillState.listening.isTerminal)
        XCTAssertFalse(PillState.thinking.isTerminal)
        XCTAssertFalse(PillState.downloading.isTerminal)
        XCTAssertFalse(PillState.loading.isTerminal)
        XCTAssertTrue(PillState.ready(preview: "x").isTerminal)
        XCTAssertTrue(PillState.error("x").isTerminal)
    }
}

@MainActor
final class FloatingPanelWindowTests: XCTestCase {
    func testFloatingResultPanelCanBecomeKeyForSwiftUIControls() {
        let panel = FloatingResultPanelWindow(contentSize: CGSize(width: 420, height: 260))

        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
    }
}
