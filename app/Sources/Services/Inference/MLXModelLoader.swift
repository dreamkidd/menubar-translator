import Foundation

import MLXLLM
import MLXLMCommon
import MLXLMHFAPI
import MLXLMTokenizers

struct MLXResponseGenerator: Sendable {
    let run: @Sendable (_ system: String, _ user: String, _ temperature: Double, _ maxTokens: Int) async throws -> String
}

enum MLXModelLoaderError: Error, Equatable {
    case modelUnavailable(String)
    case invalidResponse
}

protocol MLXModelLoading: Sendable {
    func responseGenerator(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> MLXResponseGenerator
}

actor MLXModelLoader: MLXModelLoading {
    private var cachedModelID: String?
    private var cachedContainer: ModelContainer?

    func responseGenerator(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> MLXResponseGenerator {
        let container = try await modelContainer(for: configuration, modelManager: modelManager)

        return MLXResponseGenerator { system, user, temperature, maxTokens in
            let session = ChatSession(
                container,
                instructions: system,
                generateParameters: GenerateParameters(
                    maxTokens: maxTokens,
                    temperature: Float(temperature)
                )
            )
            return try await session.respond(to: user)
        }
    }

    private func modelContainer(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> ModelContainer {
        if cachedModelID == configuration.modelID, let cachedContainer {
            return cachedContainer
        }

        await MainActor.run {
            modelManager.markDownloading()
        }

        do {
            let downloader = MLXHubDownloader(client: configuration.makeHubClient())
            let container = try await loadModelContainer(
                from: downloader,
                using: TokenizersLoader(),
                id: configuration.modelID
            )

            cachedModelID = configuration.modelID
            cachedContainer = container

            await MainActor.run {
                modelManager.markReady()
            }

            return container
        } catch {
            let message = errorMessage(for: error)
            await MainActor.run {
                modelManager.markUnavailable(reason: message)
            }
            throw MLXModelLoaderError.modelUnavailable(message)
        }
    }

    private func errorMessage(for error: Error) -> String {
        if let localized = (error as? LocalizedError)?.errorDescription, !localized.isEmpty {
            return localized
        }
        return String(describing: error)
    }
}
