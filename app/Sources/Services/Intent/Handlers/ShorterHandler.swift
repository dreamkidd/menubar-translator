import Foundation

struct ShorterHandler: IntentHandler {
    let intent: Intent = .shorter
    private let template: IntentPromptTemplate

    init(library: IntentPromptLibrary) throws {
        guard let template = library.template(for: .shorter) else {
            throw IntentError.missingParameters("No prompt template for shorter")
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
