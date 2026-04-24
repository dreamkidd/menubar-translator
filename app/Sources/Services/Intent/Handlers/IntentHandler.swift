import Foundation

protocol IntentHandler: Sendable {
    var intent: Intent { get }
    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt
    func postprocess(_ raw: String, for request: IntentRequest) throws -> String
}
