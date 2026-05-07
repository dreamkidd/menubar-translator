import XCTest
@testable import Nib

final class MLXBackendTests: XCTestCase {
    @MainActor
    func testIdentifierIncludesModelID() {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(output: "ok"),
            modelManager: ModelManager()
        )

        XCTAssertEqual(backend.identifier, "mlx:mlx-community/gemma-4-e2b-it-4bit")
    }

    @MainActor
    func testInferReturnsLoaderOutput() async throws {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(output: "hello-output"),
            modelManager: ModelManager()
        )

        let result = try await backend.infer(
            InferencePrompt(
                systemMessage: "You are concise.",
                userMessage: "Rewrite this.",
                temperature: 0.2,
                maxOutputTokens: 64
            )
        )

        XCTAssertEqual(result.output, "hello-output")
        XCTAssertFalse(result.rawResponse.isEmpty)
    }

    @MainActor
    func testInferMapsLoaderFailureToInferenceError() async {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(error: MLXModelLoaderError.modelUnavailable("download failed")),
            modelManager: ModelManager()
        )

        do {
            _ = try await backend.infer(
                InferencePrompt(systemMessage: "s", userMessage: "u", temperature: 0.1, maxOutputTokens: 16)
            )
            XCTFail("expected throw")
        } catch let error as InferenceError {
            switch error {
            case .backendUnavailable, .failed:
                break
            default:
                XCTFail("unexpected error: \(error)")
            }
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }
}

private struct StubMLXModelLoader: MLXModelLoading {
    let output: String?
    let error: MLXModelLoaderError?

    init(output: String) {
        self.output = output
        self.error = nil
    }

    init(error: MLXModelLoaderError) {
        self.output = nil
        self.error = error
    }

    func responseGenerator(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> MLXResponseGenerator {
        if let error {
            throw error
        }

        return MLXResponseGenerator { _, _, _, _ in
            output ?? ""
        }
    }
}
