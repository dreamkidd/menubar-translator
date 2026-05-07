import Foundation

struct MLXBackend: InferenceBackend {
    let configuration: MLXConfiguration
    let loader: any MLXModelLoading
    let modelManager: ModelManager

    init(
        configuration: MLXConfiguration,
        loader: any MLXModelLoading = MLXModelLoader(),
        modelManager: ModelManager
    ) {
        self.configuration = configuration
        self.loader = loader
        self.modelManager = modelManager
    }

    var identifier: String {
        "mlx:\(configuration.modelID)"
    }

    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        do {
            let generator = try await loader.responseGenerator(
                for: configuration,
                modelManager: modelManager
            )
            let output = try await generator.run(
                prompt.systemMessage,
                prompt.userMessage,
                prompt.temperature,
                prompt.maxOutputTokens
            )

            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                throw InferenceError.invalidResponse
            }

            return InferenceRawResult(output: trimmed, rawResponse: output)
        } catch let error as InferenceError {
            throw error
        } catch let error as MLXModelLoaderError {
            switch error {
            case .invalidResponse:
                throw InferenceError.invalidResponse
            case .modelUnavailable(let message):
                throw InferenceError.failed(message)
            }
        } catch {
            throw InferenceError.failed(error.localizedDescription)
        }
    }
}
