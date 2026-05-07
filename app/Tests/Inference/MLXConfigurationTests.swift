import XCTest
@testable import Nib

final class MLXConfigurationTests: XCTestCase {
    func testDefaultsToGemma4E2BInstructionModel() {
        let config = MLXConfiguration(environment: [:])

        XCTAssertEqual(config.modelID, "mlx-community/gemma-4-e2b-it-4bit")
        XCTAssertEqual(config.requestTimeout, 120)
        XCTAssertNil(config.huggingFaceToken)
    }

    func testReadsOverridesFromEnvironment() {
        let config = MLXConfiguration(environment: [
            "NIB_MLX_MODEL_ID": "mlx-community/gemma-4-e4b-it-4bit",
            "NIB_MLX_REQUEST_TIMEOUT": "45",
            "HF_TOKEN": "hf_test_token"
        ])

        XCTAssertEqual(config.modelID, "mlx-community/gemma-4-e4b-it-4bit")
        XCTAssertEqual(config.requestTimeout, 45)
        XCTAssertEqual(config.huggingFaceToken, "hf_test_token")
    }

    func testTrimsWhitespaceAndFallsBackForInvalidTimeout() {
        let config = MLXConfiguration(environment: [
            "NIB_MLX_MODEL_ID": "  mlx-community/gemma-4-e2b-it-mxfp4  ",
            "NIB_MLX_REQUEST_TIMEOUT": "not-a-number"
        ])

        XCTAssertEqual(config.modelID, "mlx-community/gemma-4-e2b-it-mxfp4")
        XCTAssertEqual(config.requestTimeout, 120)
    }
}
