import Foundation

struct KeyPointHandler: IntentHandler {
    let intent: Intent = .keyPoint
    private let template: IntentPromptTemplate

    init(library: IntentPromptLibrary) throws {
        guard let template = library.template(for: .keyPoint) else {
            throw IntentError.missingParameters("No prompt template for keyPoint")
        }
        self.template = template
    }

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        template.build(input: request.text)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentError.invalidModelOutput }
        let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var s = String(line).trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("*") || s.hasPrefix("•") {
                let idx = s.index(after: s.startIndex)
                s = "- " + s[idx...].trimmingCharacters(in: .whitespaces)
            } else if !s.hasPrefix("-") && !s.isEmpty {
                s = "- " + s
            }
            return s
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
