import Foundation
import MLXLMCommon
import MLXLMTokenizers

struct CoreMLMTTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any Tokenizer {
        let tokenizerJSONURL = directory.appendingPathComponent("tokenizer.json")
        if FileManager.default.fileExists(atPath: tokenizerJSONURL.path) {
            return try await TokenizersLoader().load(from: directory)
        }

        let vocabURL = directory.appendingPathComponent("vocab.json")
        if FileManager.default.fileExists(atPath: vocabURL.path) {
            return try MarianVocabTokenizer(vocabURL: vocabURL)
        }

        return try await TokenizersLoader().load(from: directory)
    }
}

struct MarianVocabTokenizer: Tokenizer {
    let tokenToID: [String: Int]
    let idToToken: [Int: String]
    let candidateTokensByFirstCharacter: [Character: [String]]
    let specialTokenIDs: Set<Int>

    let bosToken: String? = nil
    let eosToken: String? = "</s>"
    let unknownToken: String? = "<unk>"

    init(vocabURL: URL) throws {
        let data = try Data(contentsOf: vocabURL)
        let tokenToID = try JSONDecoder().decode([String: Int].self, from: data)
        self.tokenToID = tokenToID
        self.idToToken = Dictionary(uniqueKeysWithValues: tokenToID.map { ($0.value, $0.key) })
        self.specialTokenIDs = Set(["</s>", "<pad>", "<unk>"].compactMap { tokenToID[$0] })

        var grouped = [Character: [String]]()
        for token in tokenToID.keys where !token.isEmpty {
            guard let first = token.first else { continue }
            grouped[first, default: []].append(token)
        }
        self.candidateTokensByFirstCharacter = grouped.mapValues {
            $0.sorted { lhs, rhs in
                if lhs.count == rhs.count {
                    return lhs < rhs
                }
                return lhs.count > rhs.count
            }
        }
    }

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        let normalized = normalizeForSentencePiece(text)
        var tokenIDs = [Int]()
        var index = normalized.startIndex

        while index < normalized.endIndex {
            if let matched = longestTokenMatch(in: normalized, from: index) {
                tokenIDs.append(matched.id)
                index = matched.endIndex
            } else if normalized[index] == "▁" {
                index = normalized.index(after: index)
            } else {
                tokenIDs.append(tokenToID[unknownToken ?? ""] ?? 0)
                index = normalized.index(after: index)
            }
        }

        if addSpecialTokens, let eosToken, let eosTokenID = tokenToID[eosToken] {
            tokenIDs.append(eosTokenID)
        }
        return tokenIDs
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        var text = ""
        for tokenID in tokenIds {
            if skipSpecialTokens, specialTokenIDs.contains(tokenID) {
                continue
            }
            guard let token = idToToken[tokenID] else { continue }
            text += token
        }

        return text
            .replacingOccurrences(of: "▁", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func convertTokenToId(_ token: String) -> Int? {
        tokenToID[token]
    }

    func convertIdToToken(_ id: Int) -> String? {
        idToToken[id]
    }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        throw TokenizerError.missingChatTemplate
    }

    private func longestTokenMatch(in text: String, from index: String.Index) -> (id: Int, endIndex: String.Index)? {
        let firstCharacter = text[index]
        guard let candidates = candidateTokensByFirstCharacter[firstCharacter] else {
            return nil
        }

        let remainder = text[index...]
        for candidate in candidates where remainder.hasPrefix(candidate) {
            guard let id = tokenToID[candidate],
                  let endIndex = text.index(index, offsetBy: candidate.count, limitedBy: text.endIndex) else {
                continue
            }
            return (id, endIndex)
        }
        return nil
    }

    private func normalizeForSentencePiece(_ text: String) -> String {
        let punctuationNormalized = text
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "？", with: "?")
            .replacingOccurrences(of: "！", with: "!")
            .replacingOccurrences(of: "；", with: ";")
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "’", with: "'")

        let words = punctuationNormalized
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard !words.isEmpty else { return "" }
        return words.map { "▁" + $0 }.joined()
    }
}
