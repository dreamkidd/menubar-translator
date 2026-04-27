import XCTest
@testable import MenubarTranslator

final class TranslateHandlerTests: XCTestCase {
    func testBuildsQuickSystemPromptForEnglishToChinese() throws {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate,
            text: "hello",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: .englishToChinese,
            translateMode: .quick
        )
        let prompt = try handler.buildPrompt(for: req)
        XCTAssertTrue(prompt.systemMessage.contains("English to Chinese"))
        XCTAssertTrue(prompt.systemMessage.contains("translation engine"))
        XCTAssertEqual(prompt.userMessage, "hello")
    }

    func testBuildsAssistantSystemPromptForChineseToEnglish() throws {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate,
            text: "你好",
            captureSource: .selection,
            deliveryMode: .replaceSelection,
            translateDirection: .chineseToEnglish,
            translateMode: .assistant
        )
        let prompt = try handler.buildPrompt(for: req)
        XCTAssertTrue(prompt.systemMessage.contains("Chinese to English"))
        XCTAssertTrue(prompt.systemMessage.contains("bilingual assistant"))
    }

    func testThrowsWhenDirectionMissing() {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate,
            text: "hello",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: nil,
            translateMode: .quick
        )
        XCTAssertThrowsError(try handler.buildPrompt(for: req)) { error in
            guard let intentError = error as? IntentError,
                  case .missingParameters = intentError
            else {
                XCTFail("expected IntentError.missingParameters")
                return
            }
        }
    }

    func testPostprocessStripsPrefixesAndThinkTags() throws {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate, text: "x", captureSource: .clipboard,
            deliveryMode: .copyToClipboard, translateDirection: .englishToChinese, translateMode: .quick
        )
        XCTAssertEqual(try handler.postprocess("  Translation: 你好  ", for: req), "你好")
    }

    func testPostprocessRejectsOutputWithForbiddenHintsInQuickMode() {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate, text: "x", captureSource: .clipboard,
            deliveryMode: .copyToClipboard, translateDirection: .englishToChinese, translateMode: .quick
        )
        XCTAssertThrowsError(try handler.postprocess("<think>reasoning</think>你好", for: req)) { error in
            guard let err = error as? IntentError, err == .outputPolicyViolation else {
                XCTFail("expected outputPolicyViolation")
                return
            }
        }
    }

    func testPostprocessThrowsOnEmptyOutput() {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate, text: "x", captureSource: .clipboard,
            deliveryMode: .copyToClipboard, translateDirection: .englishToChinese, translateMode: .quick
        )
        XCTAssertThrowsError(try handler.postprocess("   ", for: req)) { error in
            guard let err = error as? IntentError, err == .invalidModelOutput else {
                XCTFail("expected invalidModelOutput")
                return
            }
        }
    }
}
