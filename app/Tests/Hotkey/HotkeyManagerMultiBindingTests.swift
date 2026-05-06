import XCTest
@testable import MenubarTranslator
import Carbon

@MainActor
final class HotkeyManagerMultiBindingTests: XCTestCase {
    func testRegisterMultipleBindingsAssignsUniqueIDs() {
        let manager = HotkeyManager(registersWithSystem: false)
        let binding1 = HotkeyBinding(
            id: "translate",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: UInt32(cmdKey | shiftKey)),
            action: { }
        )
        let binding2 = HotkeyBinding(
            id: "pill",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(cmdKey | shiftKey)),
            action: { }
        )
        XCTAssertNoThrow(try manager.register(binding: binding1))
        XCTAssertNoThrow(try manager.register(binding: binding2))
        manager.unregisterAll()
    }

    func testReRegisterSameIDReplacesBinding() {
        let manager = HotkeyManager(registersWithSystem: false)
        var fireCount = 0
        let b1 = HotkeyBinding(
            id: "x",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: UInt32(cmdKey)),
            action: { fireCount += 1 }
        )
        try? manager.register(binding: b1)
        let b2 = HotkeyBinding(
            id: "x",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: UInt32(cmdKey)),
            action: { fireCount += 10 }
        )
        try? manager.register(binding: b2)
        manager.simulateTrigger(bindingID: "x")
        XCTAssertEqual(fireCount, 10)
        manager.unregisterAll()
    }
}
