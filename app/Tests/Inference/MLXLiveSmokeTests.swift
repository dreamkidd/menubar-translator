import XCTest
@testable import Nib

@MainActor
final class MLXLiveSmokeTests: XCTestCase {
    private static let smokeFlagPath = "/private/tmp/nib-run-real-mlx-smoke"

    func testRealBackendDownloadsAndGenerates() async throws {
        let environment = ProcessInfo.processInfo.environment
        let shouldRunFromEnvironment = environment["NIB_RUN_REAL_MLX_SMOKE"] == "1"
        let shouldRunFromFlagFile = FileManager.default.fileExists(atPath: Self.smokeFlagPath)
        guard shouldRunFromEnvironment || shouldRunFromFlagFile else {
            throw XCTSkip(
                "Set NIB_RUN_REAL_MLX_SMOKE=1 or create \(Self.smokeFlagPath) to run the live MLX smoke test."
            )
        }

        let modelManager = ModelManager()
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: environment),
            modelManager: modelManager
        )

        let result = try await backend.infer(
            InferencePrompt(
                systemMessage: "You are a concise writing assistant. Reply with only the rewritten text.",
                userMessage: "Rewrite this in plain English: team sync moved to 3pm, please update your notes.",
                temperature: 0.1,
                maxOutputTokens: 48
            )
        )

        XCTAssertFalse(result.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertEqual(modelManager.status, .ready)
    }
}
