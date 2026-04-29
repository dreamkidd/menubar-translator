import XCTest
@testable import MenubarTranslator

final class AllIntentsIntegrationTests: XCTestCase {
    @MainActor
    func testAllSixIntentsRoundTripThroughDefaultEngineAndMockBackend() async throws {
        let library = try IntentPromptLibrary.loadBundled()
        let registry = IntentRegistry(handlers: [
            TranslateHandler(),
            try PolishHandler(library: library),
            try FormalizeHandler(library: library),
            try ShorterHandler(library: library),
            try KeyPointHandler(library: library),
            try LongHandler(library: library)
        ])
        let engine = DefaultIntentEngine(backend: MockBackend(), registry: registry)

        for intent in Intent.allCases {
            let req = IntentRequest(
                intent: intent,
                text: "some input text",
                captureSource: .selection,
                deliveryMode: .replaceSelection,
                translateDirection: intent == .translate ? .englishToChinese : nil,
                translateMode: intent == .translate ? .quick : nil
            )
            let result = try await engine.execute(req)
            XCTAssertEqual(result.intent, intent, "intent roundtrip failed for \(intent)")
            XCTAssertFalse(result.output.isEmpty, "empty output for \(intent)")
        }
    }
}
