import Foundation

struct MockBackend: InferenceBackend {
    let identifier: String = "mock:echo"

    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        try await Task.sleep(nanoseconds: 150_000_000)
        let output = "[mock] \(prompt.userMessage)"
        return InferenceRawResult(output: output, rawResponse: "{\"mock\":true}")
    }
}
