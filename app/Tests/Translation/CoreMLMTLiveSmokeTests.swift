import XCTest
@testable import Nib

final class CoreMLMTLiveSmokeTests: XCTestCase {
    func testRealChineseToEnglishCoreMLPackageTranslates() async throws {
        let environment = ProcessInfo.processInfo.environment
        let markerPath = "/private/tmp/nib-run-real-coreml-mt-smoke"
        guard environment["NIB_RUN_REAL_COREML_MT_SMOKE"] == "1"
            || FileManager.default.fileExists(atPath: markerPath) else {
            throw XCTSkip("Set NIB_RUN_REAL_COREML_MT_SMOKE=1 or create \(markerPath) to run the live Core ML MT smoke test.")
        }

        let modelRoot = try modelRootURL(
            environmentValue: environment["NIB_COREML_MT_MODEL_ROOT"],
            markerPath: markerPath
        )
        let backend = CoreMLMTBackend(specs: CoreMLMTBackend.defaultSpecs(modelRootDirectory: modelRoot))
        let output = try await backend.translate(
            LocalTranslationRequest(
                text: "你好，世界",
                direction: .chineseToEnglish,
                captureSource: .manualInput,
                mode: .quick
            )
        )

        XCTAssertFalse(output.text.isEmpty)
        XCTAssertLessThanOrEqual(output.text.count, 200)
        let lowercasedOutput = output.text.lowercased()
        XCTAssertTrue(
            lowercasedOutput.contains("hello") || lowercasedOutput.contains("world"),
            "Unexpected Core ML MT output: \(output.text)"
        )
    }

    private func modelRootURL(environmentValue: String?, markerPath: String) throws -> URL {
        if let environmentValue {
            return URL(fileURLWithPath: environmentValue, isDirectory: true)
        }

        let markerURL = URL(fileURLWithPath: markerPath)
        let markerContents = (try? String(contentsOf: markerURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let markerContents, !markerContents.isEmpty {
            return URL(fileURLWithPath: markerContents, isDirectory: true)
        }

        return CoreMLMTBackend.defaultModelRootDirectory()
    }
}
