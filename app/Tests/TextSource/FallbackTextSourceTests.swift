import XCTest
@testable import Nib

private struct FallbackStubTextSource: SanitizedTextSource {
    let result: Result<String, Error>

    func readSanitizedText(maxLength: Int) throws -> String {
        try result.get()
    }
}

final class FallbackTextSourceTests: XCTestCase {
    func testReadSanitizedTextUsesPrimaryBeforeFallback() throws {
        let source = FallbackTextSource(
            primary: FallbackStubTextSource(result: .success("primary")),
            fallback: FallbackStubTextSource(result: .success("fallback"))
        )

        let text = try source.readSanitizedText(maxLength: 1_500)

        XCTAssertEqual(text, "primary")
    }

    func testReadSanitizedTextUsesFallbackWhenPrimaryFails() throws {
        let source = FallbackTextSource(
            primary: FallbackStubTextSource(result: .failure(TextSourceError.noSelectedText)),
            fallback: FallbackStubTextSource(result: .success("fallback"))
        )

        let text = try source.readSanitizedText(maxLength: 1_500)

        XCTAssertEqual(text, "fallback")
    }
}
