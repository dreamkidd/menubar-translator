import Foundation

struct LongHandler: IntentHandler {
    let intent: Intent = .long
    private let template: IntentPromptTemplate

    init(library: IntentPromptLibrary) throws {
        guard let template = library.template(for: .long) else {
            throw IntentError.missingParameters("No prompt template for long")
        }
        self.template = template
    }

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        template.build(input: request.text)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentError.invalidModelOutput }
        return trimmed
    }
}
