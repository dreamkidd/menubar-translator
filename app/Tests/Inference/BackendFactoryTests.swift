import XCTest
@testable import Nib

final class BackendFactoryTests: XCTestCase {
    @MainActor
    func testReturnsMLXBackendWithDefaultModelWhenEnvMissing() {
        let manager = ModelManager()
        let backend = BackendFactory.makeDefaultBackend(environment: [:], modelManager: manager)

        XCTAssertEqual(backend.identifier, "mlx:mlx-community/gemma-4-e2b-it-4bit")
        XCTAssertEqual(manager.status, .idle)
    }

    @MainActor
    func testReturnsMLXBackendWithOverrideModel() {
        let manager = ModelManager()
        let backend = BackendFactory.makeDefaultBackend(
            environment: ["NIB_MLX_MODEL_ID": "mlx-community/gemma-4-e4b-it-4bit"],
            modelManager: manager
        )

        XCTAssertEqual(backend.identifier, "mlx:mlx-community/gemma-4-e4b-it-4bit")
    }
}
