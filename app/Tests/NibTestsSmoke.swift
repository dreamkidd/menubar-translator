import XCTest
@testable import Nib

final class NibTestsSmoke: XCTestCase {
    func testHarnessLoads() {
        XCTAssertTrue(true)
    }

    func testMenuBarSettingsEntryUsesSettingsLink() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repositoryRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourceURL = repositoryRoot
            .appendingPathComponent("app/Sources/Features/MenuBar/MenuBarContentView.swift")
        let source = try String(contentsOf: sourceURL)

        XCTAssertTrue(source.contains("SettingsLink"))
        XCTAssertTrue(source.contains("NSApp.activate(ignoringOtherApps: true)"))
        XCTAssertFalse(source.contains("showSettingsWindow:"))
    }
}
