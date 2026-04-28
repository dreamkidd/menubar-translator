import Foundation

struct IntentPromptTemplate: Codable, Sendable {
    let system: String
    let user: String
    let temperature: Double
    let maxOutputTokens: Int

    func build(input: String) -> InferencePrompt {
        InferencePrompt(
            systemMessage: system,
            userMessage: user.replacingOccurrences(of: "{input}", with: input),
            temperature: temperature,
            maxOutputTokens: maxOutputTokens
        )
    }
}

struct IntentPromptLibrary: Sendable {
    private let templates: [String: IntentPromptTemplate]

    init(templates: [String: IntentPromptTemplate]) {
        self.templates = templates
    }

    func template(for intent: Intent) -> IntentPromptTemplate? {
        templates[intent.rawValue]
    }

    static func loadBundled(bundle: Bundle = .main) throws -> IntentPromptLibrary {
        guard let url = bundle.url(forResource: "IntentPrompts", withExtension: "json") else {
            throw IntentError.missingParameters("IntentPrompts.json not found in bundle")
        }
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode([String: IntentPromptTemplate].self, from: data)
        return IntentPromptLibrary(templates: decoded)
    }
}
