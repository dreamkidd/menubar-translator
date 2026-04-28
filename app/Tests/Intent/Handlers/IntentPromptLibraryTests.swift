import XCTest
@testable import MenubarTranslator

final class IntentPromptLibraryTests: XCTestCase {
    func testLoadsPolishTemplate() throws {
        let library = try IntentPromptLibrary.loadBundled()
        let template = try XCTUnwrap(library.template(for: .polish))
        XCTAssertFalse(template.system.isEmpty)
        XCTAssertTrue(template.user.contains("{input}"))
    }

    func testLoadsAllNonTranslateIntents() throws {
        let library = try IntentPromptLibrary.loadBundled()
        XCTAssertNotNil(library.template(for: .polish))
        XCTAssertNotNil(library.template(for: .formalize))
        XCTAssertNotNil(library.template(for: .shorter))
        XCTAssertNotNil(library.template(for: .keyPoint))
        XCTAssertNotNil(library.template(for: .long))
    }

    func testTranslateTemplateIsBuiltInlineAndNotInLibrary() throws {
        let library = try IntentPromptLibrary.loadBundled()
        XCTAssertNil(library.template(for: .translate))
    }
}
