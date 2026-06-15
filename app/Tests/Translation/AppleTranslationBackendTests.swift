import XCTest
@testable import Nib

private struct StubAppleTranslationRunner: AppleTranslationRunning {
    let output: Result<String, Error>

    func translate(_ request: LocalTranslationRequest) async throws -> String {
        try output.get()
    }
}

final class AppleTranslationBackendTests: XCTestCase {
    func testAsyncTimeoutReturnsValueBeforeDeadline() async throws {
        let value = try await AsyncTimeout.run(timeoutNanoseconds: 1_000_000_000) {
            "ready"
        }

        XCTAssertEqual(value, "ready")
    }

    func testAsyncTimeoutThrowsWhenOperationExceedsDeadline() async {
        do {
            _ = try await AsyncTimeout.run(timeoutNanoseconds: 1_000_000) {
                try await Task.sleep(nanoseconds: 1_000_000_000)
                return "late"
            }
            XCTFail("Expected timeout")
        } catch let error as AsyncTimeoutError {
            XCTAssertEqual(error, .timedOut)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTranslateUsesInjectedRunner() async throws {
        let backend = AppleTranslationBackend(
            runner: StubAppleTranslationRunner(output: .success("你好"))
        )

        let output = try await backend.translate(
            LocalTranslationRequest(
                text: "hello",
                direction: .englishToChinese,
                captureSource: .selection,
                mode: .quick
            )
        )

        XCTAssertEqual(output.text, "你好")
        XCTAssertEqual(output.rawText, "你好")
        XCTAssertEqual(backend.identifier, "apple-translation")
    }

    func testTranslateMapsSystemUnsupportedLanguageToLocalUnsupportedPair() async {
        let backend = AppleTranslationBackend(
            runner: StubAppleTranslationRunner(
                output: .failure(AppleTranslationSystemError.unsupportedLanguagePair)
            )
        )

        do {
            _ = try await backend.translate(
                LocalTranslationRequest(
                    text: "hello",
                    direction: .englishToChinese,
                    captureSource: .clipboard,
                    mode: .quick
                )
            )
            XCTFail("Expected unsupported language pair")
        } catch let error as LocalTranslationError {
            XCTAssertEqual(
                error,
                .unsupportedLanguagePair(source: "en", target: "zh")
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTranslateMapsTimeoutToBackendUnavailable() async {
        let backend = AppleTranslationBackend(
            runner: StubAppleTranslationRunner(
                output: .failure(AppleTranslationSystemError.timedOut)
            )
        )

        do {
            _ = try await backend.translate(
                LocalTranslationRequest(
                    text: "hello",
                    direction: .englishToChinese,
                    captureSource: .clipboard,
                    mode: .quick
                )
            )
            XCTFail("Expected backend unavailable")
        } catch let error as LocalTranslationError {
            XCTAssertEqual(
                error,
                .backendUnavailable("Apple Translation did not respond before the local timeout.")
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
