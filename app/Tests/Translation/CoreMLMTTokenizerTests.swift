import XCTest
@testable import Nib

final class CoreMLMTTokenizerTests: XCTestCase {
    func testLoadsMarianVocabTokenizerWithoutTokenizerJSON() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeVocab(
            [
                "<unk>": 0,
                "</s>": 1,
                "<pad>": 2,
                "▁Hello": 3,
                "▁world": 4,
                "你": 5,
                "好": 6,
                "世界": 7
            ],
            to: directory.appendingPathComponent("vocab.json")
        )

        let tokenizer = try await CoreMLMTTokenizerLoader().load(from: directory)

        XCTAssertEqual(tokenizer.encode(text: "Hello world", addSpecialTokens: false), [3, 4])
        XCTAssertEqual(tokenizer.encode(text: "你好世界", addSpecialTokens: false), [5, 6, 7])
        XCTAssertEqual(tokenizer.decode(tokenIds: [3, 4], skipSpecialTokens: true), "Hello world")
    }

    private func writeVocab(_ vocab: [String: Int], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: vocab, options: [.sortedKeys])
        try data.write(to: url)
    }
}
