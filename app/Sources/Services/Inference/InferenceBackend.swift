import Foundation

protocol InferenceBackend: Sendable {
    var identifier: String { get }
    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult
}
