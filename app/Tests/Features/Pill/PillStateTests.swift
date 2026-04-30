import XCTest
@testable import MenubarTranslator

final class PillStateTests: XCTestCase {
    func testIdleIsInitial() {
        let state = PillState.idle
        XCTAssertEqual(state, .idle)
    }

    func testDescriptionProvidesLabel() {
        XCTAssertEqual(PillState.listening.label, "Listening…")
        XCTAssertEqual(PillState.thinking.label, "Thinking…")
        XCTAssertEqual(PillState.ready(preview: "ok").label, "ok")
        XCTAssertEqual(PillState.error("Oops").label, "Oops")
    }

    func testIsTerminalOnlyForReadyAndError() {
        XCTAssertFalse(PillState.idle.isTerminal)
        XCTAssertFalse(PillState.listening.isTerminal)
        XCTAssertFalse(PillState.thinking.isTerminal)
        XCTAssertTrue(PillState.ready(preview: "x").isTerminal)
        XCTAssertTrue(PillState.error("x").isTerminal)
    }
}
