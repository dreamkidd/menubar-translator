# MLX Gemma 4 Backend Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the app's Ollama-based inference path with a native MLX backend that downloads and caches a default Gemma 4 E2B model from Hugging Face, while preserving the existing `IntentEngine` and `InferenceBackend` abstraction.

**Architecture:** Keep the current `InferenceBackend` protocol and intent pipeline unchanged. Add a focused MLX configuration and loader layer, wire `BackendFactory` to always build `MLXBackend`, surface model readiness through `ModelManager`, and keep most intent and integration tests on `MockBackend` so they remain deterministic and offline.

**Tech Stack:** Swift 5.10, XcodeGen, XCTest, `mlx-swift-lm` 3.31.3, `MLXHuggingFace`, `swift-huggingface`, `swift-transformers`

---

## File Map

**Create:**

- `app/Sources/Services/Inference/MLXConfiguration.swift`
- `app/Sources/Services/Inference/MLXModelLoader.swift`
- `app/Sources/Services/Inference/MLXBackend.swift`
- `app/Tests/Inference/MLXConfigurationTests.swift`
- `app/Tests/Inference/MLXBackendTests.swift`
- `app/Tests/Model/ModelManagerTests.swift`
- `app/Tests/App/AppModelMLXStatusTests.swift`

**Modify:**

- `project.yml`
- `README.md`
- `app/Sources/Services/Inference/BackendFactory.swift`
- `app/Sources/Services/Model/ModelManager.swift`
- `app/Sources/App/AppModel.swift`
- `app/Sources/Features/Settings/SettingsView.swift`
- `app/Tests/Inference/BackendFactoryTests.swift`

**Delete:**

- `app/Sources/Services/Inference/OllamaBackend.swift`
- `app/Tests/Inference/OllamaBackendTests.swift`

---

### Task 1: Add MLX SwiftPM Dependencies And Lock The New Configuration Surface

**Files:**
- Modify: `project.yml`
- Create: `app/Sources/Services/Inference/MLXConfiguration.swift`
- Create: `app/Tests/Inference/MLXConfigurationTests.swift`

- [ ] **Step 1: Add package dependencies to `project.yml`**

Add a top-level `packages` section and attach the products to the `Nib` target:

```yaml
packages:
  mlx-swift-lm:
    url: https://github.com/ml-explore/mlx-swift-lm
    from: 3.31.3
  swift-huggingface:
    url: https://github.com/huggingface/swift-huggingface
    from: 0.9.0
  swift-transformers:
    url: https://github.com/huggingface/swift-transformers
    from: 1.3.0

targets:
  Nib:
    type: application
    platform: macOS
    dependencies:
      - package: mlx-swift-lm
        product: MLXLLM
      - package: mlx-swift-lm
        product: MLXLMCommon
      - package: mlx-swift-lm
        product: MLXHuggingFace
      - package: swift-huggingface
        product: HuggingFace
      - package: swift-transformers
        product: Tokenizers
```

- [ ] **Step 2: Write the failing configuration tests**

Create `app/Tests/Inference/MLXConfigurationTests.swift`:

```swift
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
```

- [ ] **Step 3: Run the test to verify it fails**

Run:

```bash
xcodegen generate
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/MLXConfigurationTests
```

Expected: FAIL with `Cannot find 'MLXConfiguration' in scope`.

- [ ] **Step 4: Implement `MLXConfiguration.swift`**

Create `app/Sources/Services/Inference/MLXConfiguration.swift`:

```swift
import Foundation

struct MLXConfiguration: Sendable, Equatable {
    static let defaultModelID = "mlx-community/gemma-4-e2b-it-4bit"
    static let defaultRequestTimeout: TimeInterval = 120

    let modelID: String
    let requestTimeout: TimeInterval
    let huggingFaceToken: String?

    init(environment: [String: String]) {
        let rawModelID = environment["NIB_MLX_MODEL_ID"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawToken = environment["HF_TOKEN"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTimeout = environment["NIB_MLX_REQUEST_TIMEOUT"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        self.modelID = (rawModelID?.isEmpty == false) ? rawModelID! : Self.defaultModelID
        self.requestTimeout = TimeInterval(rawTimeout ?? "") ?? Self.defaultRequestTimeout
        self.huggingFaceToken = (rawToken?.isEmpty == false) ? rawToken : nil
    }
}
```

- [ ] **Step 5: Re-run the test to verify it passes**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/MLXConfigurationTests
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 6: Commit**

```bash
git add project.yml app/Sources/Services/Inference/MLXConfiguration.swift app/Tests/Inference/MLXConfigurationTests.swift
git commit -m "feat: add MLX configuration and package dependencies"
```

---

### Task 2: Expand `ModelManager` Into A Real Model Lifecycle State Machine

**Files:**
- Modify: `app/Sources/Services/Model/ModelManager.swift`
- Create: `app/Tests/Model/ModelManagerTests.swift`

- [ ] **Step 1: Write the failing state-machine tests**

Create `app/Tests/Model/ModelManagerTests.swift`:

```swift
import XCTest
@testable import Nib

@MainActor
final class ModelManagerTests: XCTestCase {
    func testStartsIdle() {
        XCTAssertEqual(ModelManager().status, .idle)
    }

    func testTransitionsThroughPreparingStates() {
        let manager = ModelManager()

        manager.markDownloading()
        XCTAssertEqual(manager.status, .downloading)

        manager.markLoading()
        XCTAssertEqual(manager.status, .loading)

        manager.markReady()
        XCTAssertEqual(manager.status, .ready)
    }

    func testMarksUnavailableWithReason() {
        let manager = ModelManager()

        manager.markUnavailable(reason: "Missing Hugging Face token")

        XCTAssertEqual(manager.status, .unavailable(reason: "Missing Hugging Face token"))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/ModelManagerTests
```

Expected: FAIL because `Status.idle`, `markDownloading()`, and `markLoading()` do not exist yet.

- [ ] **Step 3: Implement the status expansion**

Update `app/Sources/Services/Model/ModelManager.swift`:

```swift
import Foundation

@MainActor
final class ModelManager: ObservableObject {
    enum Status: Equatable {
        case idle
        case downloading
        case loading
        case ready
        case unavailable(reason: String)

        var description: String {
            switch self {
            case .idle:
                return "Idle"
            case .downloading:
                return "Downloading model…"
            case .loading:
                return "Loading model…"
            case .ready:
                return "Ready"
            case .unavailable(let reason):
                return "Unavailable: \(reason)"
            }
        }
    }

    @Published private(set) var status: Status = .idle

    func markDownloading() {
        status = .downloading
    }

    func markLoading() {
        status = .loading
    }

    func markReady() {
        status = .ready
    }

    func markUnavailable(reason: String) {
        status = .unavailable(reason: reason)
    }
}
```

- [ ] **Step 4: Re-run the test to verify it passes**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/ModelManagerTests
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Model/ModelManager.swift app/Tests/Model/ModelManagerTests.swift
git commit -m "feat: add model lifecycle states"
```

---

### Task 3: Add A Cached MLX Loader And A Unit-Testable MLX Backend

**Files:**
- Create: `app/Sources/Services/Inference/MLXModelLoader.swift`
- Create: `app/Sources/Services/Inference/MLXBackend.swift`
- Create: `app/Tests/Inference/MLXBackendTests.swift`

- [ ] **Step 1: Write the failing backend tests**

Create `app/Tests/Inference/MLXBackendTests.swift`:

```swift
import XCTest
@testable import Nib

final class MLXBackendTests: XCTestCase {
    func testIdentifierIncludesModelID() {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(output: "ok")
        )

        XCTAssertEqual(backend.identifier, "mlx:mlx-community/gemma-4-e2b-it-4bit")
    }

    func testInferReturnsLoaderOutput() async throws {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(output: "hello-output")
        )

        let result = try await backend.infer(
            InferencePrompt(systemMessage: "You are concise.", userMessage: "Rewrite this.", temperature: 0.2, maxOutputTokens: 64)
        )

        XCTAssertEqual(result.output, "hello-output")
        XCTAssertFalse(result.rawResponse.isEmpty)
    }

    func testInferMapsLoaderFailureToInferenceError() async {
        let backend = MLXBackend(
            configuration: MLXConfiguration(environment: [:]),
            loader: StubMLXModelLoader(error: MLXModelLoaderError.modelUnavailable("download failed"))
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
        return MLXResponseGenerator { _, _, _ in
            output ?? ""
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/MLXBackendTests
```

Expected: FAIL because `MLXBackend`, `MLXModelLoading`, `MLXResponseGenerator`, and `MLXModelLoaderError` do not exist.

- [ ] **Step 3: Implement the loader seam and backend**

Create `app/Sources/Services/Inference/MLXModelLoader.swift`:

```swift
import Foundation

import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

struct MLXResponseGenerator: Sendable {
    let run: @Sendable (_ system: String, _ user: String, _ maxTokens: Int) async throws -> String
}

enum MLXModelLoaderError: Error, Equatable {
    case modelUnavailable(String)
    case timedOut
}

protocol MLXModelLoading: Sendable {
    func responseGenerator(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> MLXResponseGenerator
}

actor MLXModelLoader: MLXModelLoading {
    private var cachedModelID: String?
    private var cachedGenerator: MLXResponseGenerator?

    func responseGenerator(
        for configuration: MLXConfiguration,
        modelManager: ModelManager
    ) async throws -> MLXResponseGenerator {
        if cachedModelID == configuration.modelID, let cachedGenerator {
            return cachedGenerator
        }

        await MainActor.run { modelManager.markLoading() }

        do {
            let container = try await LLMModelFactory.shared.loadContainer(
                from: HubClient.default,
                using: #huggingFaceTokenizerLoader(),
                configuration: .init(id: configuration.modelID)
            )

            let generator = MLXResponseGenerator { system, user, maxTokens in
                let parameters = GenerateParameters(maxTokens: maxTokens)
                let session = ChatSession(
                    container,
                    instructions: system,
                    generateParameters: parameters
                )
                return try await session.respond(to: user)
            }

            cachedModelID = configuration.modelID
            cachedGenerator = generator
            await MainActor.run { modelManager.markReady() }
            return generator
        } catch {
            await MainActor.run {
                modelManager.markUnavailable(reason: error.localizedDescription)
            }
            throw MLXModelLoaderError.modelUnavailable(error.localizedDescription)
        }
    }
}
```

Create `app/Sources/Services/Inference/MLXBackend.swift`:

```swift
import Foundation

struct MLXBackend: InferenceBackend {
    let configuration: MLXConfiguration
    let loader: any MLXModelLoading
    let modelManager: ModelManager

    init(
        configuration: MLXConfiguration,
        loader: any MLXModelLoading = MLXModelLoader(),
        modelManager: ModelManager = ModelManager()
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
                prompt.maxOutputTokens
            )

            guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw InferenceError.invalidResponse
            }

            return InferenceRawResult(output: output, rawResponse: output)
        } catch let error as InferenceError {
            throw error
        } catch let error as MLXModelLoaderError {
            switch error {
            case .timedOut:
                throw InferenceError.timeout
            case .modelUnavailable(let message):
                throw InferenceError.failed(message)
            }
        } catch {
            throw InferenceError.failed(error.localizedDescription)
        }
    }
}
```

- [ ] **Step 4: Re-run the test to verify it passes**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/MLXBackendTests
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Inference/MLXModelLoader.swift app/Sources/Services/Inference/MLXBackend.swift app/Tests/Inference/MLXBackendTests.swift
git commit -m "feat: add native MLX backend"
```

---

### Task 4: Flip `BackendFactory` To MLX-Only And Remove Ollama

**Files:**
- Modify: `app/Sources/Services/Inference/BackendFactory.swift`
- Modify: `app/Tests/Inference/BackendFactoryTests.swift`
- Delete: `app/Sources/Services/Inference/OllamaBackend.swift`
- Delete: `app/Tests/Inference/OllamaBackendTests.swift`

- [ ] **Step 1: Rewrite the factory tests for MLX**

Update `app/Tests/Inference/BackendFactoryTests.swift`:

```swift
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/BackendFactoryTests
```

Expected: FAIL because the factory still builds `OllamaBackend` and uses `MENUBAR_TRANSLATOR_*`.

- [ ] **Step 3: Replace the factory and delete Ollama**

Update `app/Sources/Services/Inference/BackendFactory.swift`:

```swift
import Foundation

@MainActor
enum BackendFactory {
    static func makeDefaultBackend(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        modelManager: ModelManager
    ) -> any InferenceBackend {
        let configuration = MLXConfiguration(environment: environment)
        return MLXBackend(configuration: configuration, modelManager: modelManager)
    }
}
```

Delete:

```text
app/Sources/Services/Inference/OllamaBackend.swift
app/Tests/Inference/OllamaBackendTests.swift
```

- [ ] **Step 4: Re-run the factory test to verify it passes**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/BackendFactoryTests
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Inference/BackendFactory.swift app/Tests/Inference/BackendFactoryTests.swift
git rm app/Sources/Services/Inference/OllamaBackend.swift app/Tests/Inference/OllamaBackendTests.swift
git commit -m "refactor: replace ollama backend with MLX default factory"
```

---

### Task 5: Surface MLX Readiness In AppModel And Settings

**Files:**
- Modify: `app/Sources/App/AppModel.swift`
- Modify: `app/Sources/Features/Settings/SettingsView.swift`
- Create: `app/Tests/App/AppModelMLXStatusTests.swift`

- [ ] **Step 1: Write the failing UI behavior tests**

Create `app/Tests/App/AppModelMLXStatusTests.swift`:

```swift
import XCTest
@testable import Nib

@MainActor
final class AppModelMLXStatusTests: XCTestCase {
    func testDownloadingStatusUsesUserVisibleCopy() {
        let manager = ModelManager()
        manager.markDownloading()

        XCTAssertEqual(manager.status.description, "Downloading model…")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/AppModelMLXStatusTests
```

Expected: FAIL because the new test file is not present yet or the status description does not match the final copy.

- [ ] **Step 3: Update app wiring and the Settings model section**

Update `app/Sources/App/AppModel.swift` so the default backend path remains:

```swift
let backend = BackendFactory.makeDefaultBackend(modelManager: resolvedModelManager)
```

and do not add any fallback to `MockBackend` inside `AppModel`.

Update `app/Sources/Features/Settings/SettingsView.swift`:

```swift
Section("Model") {
    LabeledContent("Backend", value: "MLX")
    LabeledContent("Model ID", value: MLXConfiguration(environment: ProcessInfo.processInfo.environment).modelID)
    LabeledContent("Status", value: appModel.modelManager.status.description)

    Text("Nib downloads the configured MLX model from Hugging Face on first use and reuses the local cache for later requests.")
        .font(.footnote)
        .foregroundStyle(.secondary)
}
```

Remove the old placeholder copy:

```swift
Text("Model download and lifecycle management will land after the first usable shell is stable.")
```

- [ ] **Step 4: Re-run targeted tests**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/AppModelMLXStatusTests
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/App/AppModel.swift app/Sources/Features/Settings/SettingsView.swift
git commit -m "feat: surface MLX model status in settings"
```

---

### Task 6: Update Docs And Run End-To-End Verification

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Update README bootstrap and runtime configuration**

Add a concise section to `README.md`:

```md
## Local MLX Inference

Nib now uses native MLX inference by default on Apple Silicon.

Optional environment variables:

- `NIB_MLX_MODEL_ID` — override the default `mlx-community/gemma-4-e2b-it-4bit`
- `NIB_MLX_REQUEST_TIMEOUT` — request timeout in seconds
- `HF_TOKEN` — optional Hugging Face token for gated models

First use will download the selected model from Hugging Face and cache it locally.
```

Also replace stale translator-first wording so the README no longer claims local inference is only a future spike.

- [ ] **Step 2: Regenerate the project**

Run:

```bash
xcodegen generate
```

Expected: `Nib.xcodeproj` regenerates successfully with the new package dependencies.

- [ ] **Step 3: Run focused inference tests**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/MLXConfigurationTests
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/MLXBackendTests
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:NibTests/BackendFactoryTests
```

Expected: all three invocations return `** TEST SUCCEEDED **`.

- [ ] **Step 4: Run the full test suite**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme NibTests test -destination 'platform=macOS' -derivedDataPath build/DerivedData
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 5: Run an app build**

Run:

```bash
xcodebuild -project Nib.xcodeproj -scheme Nib build -destination 'platform=macOS' -derivedDataPath build/DerivedData
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add README.md project.yml app/Sources app/Tests
git commit -m "docs: document MLX runtime configuration"
```
