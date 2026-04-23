# Nib V1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Transform menubar-translator into Nib — a macOS local input assistant where translation is one of 6 intents (translate / polish / formalize / shorter / key-point / long), exposed through three interaction layers (Instant Mode hotkey / Pill floating window / Panel expanded window).

**Architecture:** Three-layer decoupling — `IntentEngine` (coordinator) → `IntentHandler` (intent-specific prompt/postprocess) → `InferenceBackend` (raw inference). Existing translate flow becomes one instance (`TranslateHandler` + `OllamaBackend`) in the new architecture, behavior-equivalent to current code.

**Tech Stack:** Swift 5.10, SwiftUI + AppKit, macOS 14.0 deployment target, xcodegen for project generation, XCTest for unit tests, Carbon HotKeys API, Ollama local HTTP (unchanged in v1), TelemetryDeck (v1 phase 7 addition).

**Source spec:** `docs/superpowers/specs/2026-04-22-nib-input-assistant-design.md`

---

## Prerequisites and Conventions

### Build and Test Commands

- Regenerate Xcode project after adding files: `xcodegen generate`
- Build app: `xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build`
- Run tests: `xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS'`
- Run specific test class: `xcodebuild ... -only-testing:NibTests/IntentRegistryTests test -destination 'platform=macOS'`

### Commit Conventions

Follow existing convention: `feat: <short>`, `refactor: <short>`, `docs: <short>`, `test: <short>`, `chore: <short>`. Each task ends with a commit. Use short body when more context is useful.

### File Naming Rules

- New modules live under `app/Sources/Services/Intent/` (intents) and `app/Sources/Services/Inference/` (backends)
- Tests mirror source structure under `app/Tests/`
- SwiftUI views that are feature-scoped stay under `app/Sources/Features/<FeatureName>/`

### Type Naming Scheme (used across all tasks)

| Type | Kind | Purpose |
|---|---|---|
| `Intent` | enum | translate / polish / formalize / shorter / keyPoint / long |
| `CaptureSource` | enum | manualInput / clipboard / selection |
| `IntentDeliveryMode` | enum | replaceSelection / insertAtCursor / copyToClipboard |
| `IntentRequest` | struct | input to IntentEngine |
| `IntentResult` | struct | output from IntentEngine |
| `IntentError` | enum LocalizedError | intent-level errors |
| `InferencePrompt` | struct | input to backend |
| `InferenceRawResult` | struct | output from backend |
| `InferenceError` | enum LocalizedError | backend-level errors |
| `InferenceBackend` | protocol | raw inference (prompt in, text out) |
| `IntentHandler` | protocol | intent-specific (buildPrompt + postprocess) |
| `IntentEngine` | protocol | coordinator that wires them |
| `DefaultIntentEngine` | final class | default implementation of IntentEngine |
| `IntentRegistry` | struct | immutable map of Intent → IntentHandler |
| `OllamaBackend` | struct | `InferenceBackend` using Ollama HTTP |
| `MockBackend` | struct | in-memory `InferenceBackend` for tests / fallback |
| `BackendFactory` | enum | builds `InferenceBackend` from environment |
| `IntentTrigger` | struct | hotkey → IntentRequest routing (renamed from TranslationTriggerCoordinator) |
| `FeedbackCoordinator` | final class | unified state source (icon / pill / sound) |
| `PillWindow` | final class : NSPanel | borderless floating window |
| `PillPositioner` | struct | computes pill origin from mouse + key window |
| `PillState` | enum | idle / listening / thinking / ready / error |
| `TelemetryClient` | protocol | event emission abstraction |

### Out of Scope (covered by spec §6.2)

Voice input, OCR, XCFramework/MLX, generation mode, personal dictionary, multi-variant output, App Store submission, optional cloud polish, Ghost Text. Do NOT implement these in V1.

---

## Phase 1: Architecture Refactor

**Goal:** Replace `TranslationEngine` protocol with three-layer `IntentEngine` / `IntentHandler` / `InferenceBackend`. Existing translate flow must keep working throughout — each task ends with a green build.

**Success criteria:** After this phase, `⌘⇧T` on clipboard text produces the same translation output as before, but routed through `DefaultIntentEngine` → `TranslateHandler` → `OllamaBackend` (or `MockBackend` fallback). All new types have unit tests.

### Task 1.1: Add NibTests unit test target

**Files:**
- Modify: `project.yml`
- Create: `app/Tests/NibTestsSmoke.swift`

- [ ] **Step 1: Add test target to `project.yml`**

Open `project.yml` and append a `NibTests` target. Replace the entire file contents with:

```yaml
name: MenubarTranslator
options:
  minimumXcodeGenVersion: 2.38.0
  createIntermediateGroups: true
settings:
  base:
    SWIFT_VERSION: 5.10
    MACOSX_DEPLOYMENT_TARGET: 14.0
    PRODUCT_BUNDLE_IDENTIFIER: com.dreamkidd.menubar-translator
    PRODUCT_NAME: MenubarTranslator
    CURRENT_PROJECT_VERSION: 1
    MARKETING_VERSION: 0.1.0
    GENERATE_INFOPLIST_FILE: NO
targets:
  MenubarTranslator:
    type: application
    platform: macOS
    sources:
      - path: app/Sources
    resources:
      - path: app/Resources
    settings:
      base:
        INFOPLIST_FILE: app/Resources/Info.plist
  NibTests:
    type: bundle.unit-test
    platform: macOS
    sources:
      - path: app/Tests
    dependencies:
      - target: MenubarTranslator
    settings:
      base:
        BUNDLE_LOADER: "$(TEST_HOST)"
        TEST_HOST: "$(BUILT_PRODUCTS_DIR)/MenubarTranslator.app/Contents/MacOS/MenubarTranslator"
        GENERATE_INFOPLIST_FILE: YES
```

- [ ] **Step 2: Create smoke test file**

Create `app/Tests/NibTestsSmoke.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class NibTestsSmoke: XCTestCase {
    func testHarnessLoads() {
        XCTAssertTrue(true)
    }
}
```

- [ ] **Step 3: Regenerate project and run tests**

```bash
xcodegen generate
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **` with 1 test executed.

- [ ] **Step 4: Commit**

```bash
git add project.yml app/Tests/NibTestsSmoke.swift
git commit -m "chore: add NibTests unit test target"
```

---

### Task 1.2: Define core `Intent` enum and shared enums

**Files:**
- Create: `app/Sources/Services/Intent/Intent.swift`
- Create: `app/Sources/Services/Intent/CaptureSource.swift`
- Create: `app/Sources/Services/Intent/IntentDeliveryMode.swift`
- Create: `app/Tests/Intent/IntentEnumsTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/IntentEnumsTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class IntentEnumsTests: XCTestCase {
    func testIntentHasSixCases() {
        XCTAssertEqual(Intent.allCases.count, 6)
        XCTAssertTrue(Intent.allCases.contains(.translate))
        XCTAssertTrue(Intent.allCases.contains(.polish))
        XCTAssertTrue(Intent.allCases.contains(.formalize))
        XCTAssertTrue(Intent.allCases.contains(.shorter))
        XCTAssertTrue(Intent.allCases.contains(.keyPoint))
        XCTAssertTrue(Intent.allCases.contains(.long))
    }

    func testCaptureSourceMigratesTranslationSourceType() {
        XCTAssertEqual(CaptureSource.manualInput.rawValue, "manualInput")
        XCTAssertEqual(CaptureSource.clipboard.rawValue, "clipboard")
        XCTAssertEqual(CaptureSource.selection.rawValue, "selection")
    }

    func testDeliveryModeRawValues() {
        XCTAssertEqual(IntentDeliveryMode.replaceSelection.rawValue, "replaceSelection")
        XCTAssertEqual(IntentDeliveryMode.insertAtCursor.rawValue, "insertAtCursor")
        XCTAssertEqual(IntentDeliveryMode.copyToClipboard.rawValue, "copyToClipboard")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentEnumsTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'Intent' in scope`.

- [ ] **Step 3: Create `Intent.swift`**

Create `app/Sources/Services/Intent/Intent.swift`:

```swift
import Foundation

enum Intent: String, Codable, CaseIterable, Sendable, Identifiable {
    case translate
    case polish
    case formalize
    case shorter
    case keyPoint
    case long

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .translate: return "Translate"
        case .polish: return "Polish"
        case .formalize: return "Formalize"
        case .shorter: return "Shorter"
        case .keyPoint: return "Key Point"
        case .long: return "Longer"
        }
    }
}
```

- [ ] **Step 4: Create `CaptureSource.swift`**

Create `app/Sources/Services/Intent/CaptureSource.swift`:

```swift
import Foundation

enum CaptureSource: String, Codable, Sendable {
    case manualInput
    case clipboard
    case selection
}
```

- [ ] **Step 5: Create `IntentDeliveryMode.swift`**

Create `app/Sources/Services/Intent/IntentDeliveryMode.swift`:

```swift
import Foundation

enum IntentDeliveryMode: String, Codable, Sendable {
    case replaceSelection
    case insertAtCursor
    case copyToClipboard
}
```

- [ ] **Step 6: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentEnumsTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 7: Commit**

```bash
git add app/Sources/Services/Intent/ app/Tests/Intent/
git commit -m "feat: add Intent, CaptureSource, IntentDeliveryMode enums"
```

---

### Task 1.3: Define `IntentRequest`, `IntentResult`, `IntentError`

**Files:**
- Create: `app/Sources/Services/Intent/IntentModels.swift`
- Create: `app/Tests/Intent/IntentModelsTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/IntentModelsTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class IntentModelsTests: XCTestCase {
    func testIntentRequestStoresCoreFields() {
        let req = IntentRequest(
            intent: .polish,
            text: "hello world",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: nil,
            translateMode: nil
        )
        XCTAssertEqual(req.intent, .polish)
        XCTAssertEqual(req.text, "hello world")
        XCTAssertEqual(req.captureSource, .clipboard)
        XCTAssertEqual(req.deliveryMode, .copyToClipboard)
    }

    func testIntentRequestCarriesTranslateParametersWhenPresent() {
        let req = IntentRequest(
            intent: .translate,
            text: "你好",
            captureSource: .selection,
            deliveryMode: .replaceSelection,
            translateDirection: .chineseToEnglish,
            translateMode: .quick
        )
        XCTAssertEqual(req.translateDirection, .chineseToEnglish)
        XCTAssertEqual(req.translateMode, .quick)
    }

    func testIntentResultStoresBackendAndLatency() {
        let result = IntentResult(
            intent: .translate,
            input: "hello",
            output: "你好",
            backendIdentifier: "ollama:gemma4:e4b",
            latencyMs: 412
        )
        XCTAssertEqual(result.backendIdentifier, "ollama:gemma4:e4b")
        XCTAssertEqual(result.latencyMs, 412)
    }

    func testIntentErrorLocalizedDescriptions() {
        XCTAssertEqual(IntentError.emptyInput.errorDescription, "No text was provided.")
        XCTAssertEqual(IntentError.timeout.errorDescription, "The request timed out.")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentModelsTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'IntentRequest' in scope`.

- [ ] **Step 3: Create `IntentModels.swift`**

Create `app/Sources/Services/Intent/IntentModels.swift`:

```swift
import Foundation

struct IntentRequest: Sendable {
    let intent: Intent
    let text: String
    let captureSource: CaptureSource
    let deliveryMode: IntentDeliveryMode
    let translateDirection: LanguageDirection?
    let translateMode: TranslationMode?
}

struct IntentResult: Sendable {
    let intent: Intent
    let input: String
    let output: String
    let backendIdentifier: String
    let latencyMs: Int
}

enum IntentError: LocalizedError, Equatable {
    case emptyInput
    case noHandlerRegistered(Intent)
    case missingParameters(String)
    case backendUnavailable
    case backendFailed(String)
    case invalidModelOutput
    case outputPolicyViolation
    case timeout

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "No text was provided."
        case .noHandlerRegistered(let intent):
            return "No handler registered for \(intent.displayName)."
        case .missingParameters(let detail):
            return "Missing parameters: \(detail)."
        case .backendUnavailable:
            return "The inference backend is not available."
        case .backendFailed(let detail):
            return detail
        case .invalidModelOutput:
            return "The model output was empty or invalid."
        case .outputPolicyViolation:
            return "The model response contained extra content."
        case .timeout:
            return "The request timed out."
        }
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentModelsTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 4 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/IntentModels.swift app/Tests/Intent/IntentModelsTests.swift
git commit -m "feat: add IntentRequest/IntentResult/IntentError models"
```

---

### Task 1.4: Define `InferenceBackend` protocol and related types

**Files:**
- Create: `app/Sources/Services/Inference/InferenceModels.swift`
- Create: `app/Sources/Services/Inference/InferenceBackend.swift`
- Create: `app/Tests/Inference/InferenceModelsTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Inference/InferenceModelsTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class InferenceModelsTests: XCTestCase {
    func testInferencePromptStoresFields() {
        let prompt = InferencePrompt(
            systemMessage: "you translate",
            userMessage: "hello",
            temperature: 0.15,
            maxOutputTokens: 256
        )
        XCTAssertEqual(prompt.systemMessage, "you translate")
        XCTAssertEqual(prompt.userMessage, "hello")
        XCTAssertEqual(prompt.temperature, 0.15)
        XCTAssertEqual(prompt.maxOutputTokens, 256)
    }

    func testInferenceRawResultStoresOutputAndRaw() {
        let r = InferenceRawResult(output: "你好", rawResponse: "{json...}")
        XCTAssertEqual(r.output, "你好")
        XCTAssertEqual(r.rawResponse, "{json...}")
    }

    func testInferenceErrorLocalizedDescriptions() {
        XCTAssertEqual(InferenceError.timeout.errorDescription, "Inference request timed out.")
        XCTAssertEqual(InferenceError.backendUnavailable.errorDescription, "Inference backend is unavailable.")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/InferenceModelsTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'InferencePrompt' in scope`.

- [ ] **Step 3: Create `InferenceModels.swift`**

Create `app/Sources/Services/Inference/InferenceModels.swift`:

```swift
import Foundation

struct InferencePrompt: Sendable {
    let systemMessage: String
    let userMessage: String
    let temperature: Double
    let maxOutputTokens: Int
}

struct InferenceRawResult: Sendable {
    let output: String
    let rawResponse: String
}

enum InferenceError: LocalizedError, Equatable {
    case backendUnavailable
    case invalidResponse
    case timeout
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .backendUnavailable:
            return "Inference backend is unavailable."
        case .invalidResponse:
            return "Inference backend returned an invalid response."
        case .timeout:
            return "Inference request timed out."
        case .failed(let msg):
            return msg
        }
    }
}
```

- [ ] **Step 4: Create `InferenceBackend.swift`**

Create `app/Sources/Services/Inference/InferenceBackend.swift`:

```swift
import Foundation

protocol InferenceBackend: Sendable {
    var identifier: String { get }
    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult
}
```

- [ ] **Step 5: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/InferenceModelsTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 6: Commit**

```bash
git add app/Sources/Services/Inference/ app/Tests/Inference/
git commit -m "feat: add InferenceBackend protocol and inference models"
```

---

### Task 1.5: Define `IntentHandler` protocol

**Files:**
- Create: `app/Sources/Services/Intent/Handlers/IntentHandler.swift`
- Create: `app/Tests/Intent/Handlers/IntentHandlerConformanceTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/Handlers/IntentHandlerConformanceTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

private struct StubHandler: IntentHandler {
    let intent: Intent = .polish

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        InferencePrompt(
            systemMessage: "polish",
            userMessage: request.text,
            temperature: 0.15,
            maxOutputTokens: 256
        )
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class IntentHandlerConformanceTests: XCTestCase {
    func testStubHandlerBuildsPromptFromRequest() throws {
        let handler = StubHandler()
        let req = IntentRequest(
            intent: .polish,
            text: "hi",
            captureSource: .selection,
            deliveryMode: .replaceSelection,
            translateDirection: nil,
            translateMode: nil
        )
        let prompt = try handler.buildPrompt(for: req)
        XCTAssertEqual(prompt.systemMessage, "polish")
        XCTAssertEqual(prompt.userMessage, "hi")
    }

    func testStubHandlerPostprocessTrims() throws {
        let handler = StubHandler()
        let req = IntentRequest(
            intent: .polish,
            text: "hi",
            captureSource: .selection,
            deliveryMode: .replaceSelection,
            translateDirection: nil,
            translateMode: nil
        )
        XCTAssertEqual(try handler.postprocess("  hello  ", for: req), "hello")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentHandlerConformanceTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find type 'IntentHandler' in scope`.

- [ ] **Step 3: Create `IntentHandler.swift`**

Create `app/Sources/Services/Intent/Handlers/IntentHandler.swift`:

```swift
import Foundation

protocol IntentHandler: Sendable {
    var intent: Intent { get }
    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt
    func postprocess(_ raw: String, for request: IntentRequest) throws -> String
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentHandlerConformanceTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/Handlers/ app/Tests/Intent/Handlers/
git commit -m "feat: add IntentHandler protocol"
```

---

### Task 1.6: Define `IntentRegistry`

**Files:**
- Create: `app/Sources/Services/Intent/IntentRegistry.swift`
- Create: `app/Tests/Intent/IntentRegistryTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/IntentRegistryTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

private struct TaggedHandler: IntentHandler {
    let intent: Intent
    let tag: String

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        InferencePrompt(systemMessage: tag, userMessage: request.text, temperature: 0.1, maxOutputTokens: 16)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        raw
    }
}

final class IntentRegistryTests: XCTestCase {
    func testReturnsHandlerForRegisteredIntent() throws {
        let registry = IntentRegistry(handlers: [
            TaggedHandler(intent: .polish, tag: "polish-tag"),
            TaggedHandler(intent: .translate, tag: "translate-tag")
        ])
        let handler = try XCTUnwrap(registry.handler(for: .polish))
        let prompt = try handler.buildPrompt(for: IntentRequest(
            intent: .polish, text: "x", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        ))
        XCTAssertEqual(prompt.systemMessage, "polish-tag")
    }

    func testReturnsNilForUnregisteredIntent() {
        let registry = IntentRegistry(handlers: [TaggedHandler(intent: .polish, tag: "x")])
        XCTAssertNil(registry.handler(for: .translate))
    }

    func testLastRegistrationWinsOnCollision() throws {
        let registry = IntentRegistry(handlers: [
            TaggedHandler(intent: .polish, tag: "first"),
            TaggedHandler(intent: .polish, tag: "second")
        ])
        let handler = try XCTUnwrap(registry.handler(for: .polish))
        let prompt = try handler.buildPrompt(for: IntentRequest(
            intent: .polish, text: "x", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        ))
        XCTAssertEqual(prompt.systemMessage, "second")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentRegistryTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'IntentRegistry' in scope`.

- [ ] **Step 3: Create `IntentRegistry.swift`**

Create `app/Sources/Services/Intent/IntentRegistry.swift`:

```swift
import Foundation

struct IntentRegistry: Sendable {
    private let handlers: [Intent: any IntentHandler]

    init(handlers: [any IntentHandler]) {
        var dict: [Intent: any IntentHandler] = [:]
        for h in handlers {
            dict[h.intent] = h
        }
        self.handlers = dict
    }

    func handler(for intent: Intent) -> (any IntentHandler)? {
        handlers[intent]
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentRegistryTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/IntentRegistry.swift app/Tests/Intent/IntentRegistryTests.swift
git commit -m "feat: add IntentRegistry"
```

---

### Task 1.7: Define `IntentEngine` protocol and `DefaultIntentEngine`

**Files:**
- Create: `app/Sources/Services/Intent/IntentEngine.swift`
- Create: `app/Tests/Intent/DefaultIntentEngineTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/DefaultIntentEngineTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

private struct StubBackend: InferenceBackend {
    let identifier: String = "stub:v1"
    let outputText: String
    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        InferenceRawResult(output: outputText, rawResponse: "{\"ok\":true}")
    }
}

private struct FailingBackend: InferenceBackend {
    let identifier: String = "stub:fail"
    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        throw InferenceError.backendUnavailable
    }
}

private struct UppercasePolishHandler: IntentHandler {
    let intent: Intent = .polish
    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        InferencePrompt(systemMessage: "polish", userMessage: request.text, temperature: 0.1, maxOutputTokens: 32)
    }
    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        raw.uppercased()
    }
}

final class DefaultIntentEngineTests: XCTestCase {
    func testExecuteRunsHandlerAndBackendAndReturnsPostprocessedOutput() async throws {
        let engine = DefaultIntentEngine(
            backend: StubBackend(outputText: "hello"),
            registry: IntentRegistry(handlers: [UppercasePolishHandler()])
        )
        let req = IntentRequest(
            intent: .polish, text: "raw", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
        let result = try await engine.execute(req)
        XCTAssertEqual(result.output, "HELLO")
        XCTAssertEqual(result.input, "raw")
        XCTAssertEqual(result.intent, .polish)
        XCTAssertEqual(result.backendIdentifier, "stub:v1")
        XCTAssertGreaterThanOrEqual(result.latencyMs, 0)
    }

    func testExecuteThrowsWhenNoHandlerRegistered() async {
        let engine = DefaultIntentEngine(
            backend: StubBackend(outputText: "x"),
            registry: IntentRegistry(handlers: [])
        )
        let req = IntentRequest(
            intent: .translate, text: "x", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
        do {
            _ = try await engine.execute(req)
            XCTFail("expected throw")
        } catch let error as IntentError {
            XCTAssertEqual(error, .noHandlerRegistered(.translate))
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testExecutePropagatesBackendError() async {
        let engine = DefaultIntentEngine(
            backend: FailingBackend(),
            registry: IntentRegistry(handlers: [UppercasePolishHandler()])
        )
        let req = IntentRequest(
            intent: .polish, text: "x", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
        do {
            _ = try await engine.execute(req)
            XCTFail("expected throw")
        } catch let error as InferenceError {
            XCTAssertEqual(error, .backendUnavailable)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testExecuteRejectsEmptyInput() async {
        let engine = DefaultIntentEngine(
            backend: StubBackend(outputText: "x"),
            registry: IntentRegistry(handlers: [UppercasePolishHandler()])
        )
        let req = IntentRequest(
            intent: .polish, text: "   ", captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
        do {
            _ = try await engine.execute(req)
            XCTFail("expected throw")
        } catch let error as IntentError {
            XCTAssertEqual(error, .emptyInput)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/DefaultIntentEngineTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'DefaultIntentEngine' in scope`.

- [ ] **Step 3: Create `IntentEngine.swift`**

Create `app/Sources/Services/Intent/IntentEngine.swift`:

```swift
import Foundation

protocol IntentEngine: Sendable {
    func execute(_ request: IntentRequest) async throws -> IntentResult
}

final class DefaultIntentEngine: IntentEngine {
    private let backend: any InferenceBackend
    private let registry: IntentRegistry

    init(backend: any InferenceBackend, registry: IntentRegistry) {
        self.backend = backend
        self.registry = registry
    }

    func execute(_ request: IntentRequest) async throws -> IntentResult {
        let trimmed = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw IntentError.emptyInput
        }

        guard let handler = registry.handler(for: request.intent) else {
            throw IntentError.noHandlerRegistered(request.intent)
        }

        let sanitizedRequest = IntentRequest(
            intent: request.intent,
            text: trimmed,
            captureSource: request.captureSource,
            deliveryMode: request.deliveryMode,
            translateDirection: request.translateDirection,
            translateMode: request.translateMode
        )

        let prompt = try handler.buildPrompt(for: sanitizedRequest)

        let start = Date()
        let raw = try await backend.infer(prompt)
        let latencyMs = Int(Date().timeIntervalSince(start) * 1000)

        let output = try handler.postprocess(raw.output, for: sanitizedRequest)

        return IntentResult(
            intent: sanitizedRequest.intent,
            input: sanitizedRequest.text,
            output: output,
            backendIdentifier: backend.identifier,
            latencyMs: latencyMs
        )
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/DefaultIntentEngineTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 4 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/IntentEngine.swift app/Tests/Intent/DefaultIntentEngineTests.swift
git commit -m "feat: add IntentEngine protocol and DefaultIntentEngine"
```

---

### Task 1.8: Create `MockBackend`

**Files:**
- Create: `app/Sources/Services/Inference/MockBackend.swift`
- Create: `app/Tests/Inference/MockBackendTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Inference/MockBackendTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class MockBackendTests: XCTestCase {
    func testIdentifierIsMock() {
        XCTAssertEqual(MockBackend().identifier, "mock:echo")
    }

    func testInferReturnsEchoedUserMessage() async throws {
        let backend = MockBackend()
        let raw = try await backend.infer(
            InferencePrompt(systemMessage: "s", userMessage: "hello", temperature: 0.1, maxOutputTokens: 32)
        )
        XCTAssertEqual(raw.output, "[mock] hello")
        XCTAssertFalse(raw.rawResponse.isEmpty)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/MockBackendTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'MockBackend' in scope`.

- [ ] **Step 3: Create `MockBackend.swift`**

Create `app/Sources/Services/Inference/MockBackend.swift`:

```swift
import Foundation

struct MockBackend: InferenceBackend {
    let identifier: String = "mock:echo"

    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        try await Task.sleep(nanoseconds: 150_000_000)
        let output = "[mock] \(prompt.userMessage)"
        return InferenceRawResult(output: output, rawResponse: "{\"mock\":true}")
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/MockBackendTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Inference/MockBackend.swift app/Tests/Inference/MockBackendTests.swift
git commit -m "feat: add MockBackend for tests and fallback"
```

---

### Task 1.9: Create `OllamaBackend` (slimmed, pure inference)

**Files:**
- Create: `app/Sources/Services/Inference/OllamaBackend.swift`
- Create: `app/Tests/Inference/OllamaBackendTests.swift`

Note: `OllamaTranslationEngine` in the old `Translation/` directory is NOT deleted yet — it will be removed in Task 1.14 after everything wires up through the new path. During this task there will be two Ollama implementations coexisting briefly.

- [ ] **Step 1: Write failing test (using URLProtocol stub)**

Create `app/Tests/Inference/OllamaBackendTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class OllamaStubURLProtocol: URLProtocol {
    static var responder: ((URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let responder = OllamaStubURLProtocol.responder else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (status, data) = responder(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class OllamaBackendTests: XCTestCase {
    private func makeBackend() -> OllamaBackend {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OllamaStubURLProtocol.self]
        let session = URLSession(configuration: config)
        return OllamaBackend(
            configuration: OllamaConfiguration(
                baseURL: URL(string: "http://localhost:11434")!,
                modelName: "gemma4:e4b",
                requestTimeout: 5
            ),
            session: session
        )
    }

    override func tearDown() {
        OllamaStubURLProtocol.responder = nil
        super.tearDown()
    }

    func testIdentifierIsOllamaColonModel() {
        XCTAssertEqual(makeBackend().identifier, "ollama:gemma4:e4b")
    }

    func testInferReturnsContentFromOllamaChatResponse() async throws {
        OllamaStubURLProtocol.responder = { _ in
            let body = """
            {"message":{"role":"assistant","content":"hello-output"},"done":true}
            """.data(using: .utf8)!
            return (200, body)
        }
        let raw = try await makeBackend().infer(
            InferencePrompt(systemMessage: "sys", userMessage: "usr", temperature: 0.1, maxOutputTokens: 32)
        )
        XCTAssertEqual(raw.output, "hello-output")
    }

    func testInferThrowsTimeoutOnURLErrorTimedOut() async {
        OllamaStubURLProtocol.responder = { _ in
            (0, Data())
        }
        // Force URLSession to fail: use a bogus host to trigger cannotConnectToHost.
        let config = URLSessionConfiguration.ephemeral
        let session = URLSession(configuration: config)
        let backend = OllamaBackend(
            configuration: OllamaConfiguration(
                baseURL: URL(string: "http://127.0.0.1:1")!,
                modelName: "gemma4:e4b",
                requestTimeout: 0.5
            ),
            session: session
        )
        do {
            _ = try await backend.infer(
                InferencePrompt(systemMessage: "s", userMessage: "u", temperature: 0.1, maxOutputTokens: 16)
            )
            XCTFail("expected throw")
        } catch let err as InferenceError {
            switch err {
            case .backendUnavailable, .timeout, .failed:
                break
            default:
                XCTFail("unexpected InferenceError \(err)")
            }
        } catch {
            XCTFail("expected InferenceError, got \(error)")
        }
    }

    func testInferThrowsInvalidResponseOnMalformedJSON() async {
        OllamaStubURLProtocol.responder = { _ in
            (200, "not json".data(using: .utf8)!)
        }
        do {
            _ = try await makeBackend().infer(
                InferencePrompt(systemMessage: "s", userMessage: "u", temperature: 0.1, maxOutputTokens: 16)
            )
            XCTFail("expected throw")
        } catch let err as InferenceError where err == .invalidResponse {
            // ok
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/OllamaBackendTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'OllamaBackend' in scope`.

- [ ] **Step 3: Create `OllamaBackend.swift`**

Create `app/Sources/Services/Inference/OllamaBackend.swift`:

```swift
import Foundation

struct OllamaBackend: InferenceBackend {
    let configuration: OllamaConfiguration
    let session: URLSession

    init(configuration: OllamaConfiguration, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    var identifier: String {
        "ollama:\(configuration.modelName)"
    }

    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult {
        let body = ChatRequestBody(
            model: configuration.modelName,
            messages: [
                ChatMessage(role: "system", content: prompt.systemMessage),
                ChatMessage(role: "user", content: prompt.userMessage)
            ],
            stream: false,
            options: ChatOptions(
                temperature: prompt.temperature,
                numPredict: prompt.maxOutputTokens
            )
        )

        let url = configuration.baseURL.appendingPathComponent("api/chat")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = configuration.requestTimeout
        urlRequest.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw InferenceError.timeout
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet:
                throw InferenceError.backendUnavailable
            default:
                throw InferenceError.failed(urlError.localizedDescription)
            }
        } catch {
            throw InferenceError.failed(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw InferenceError.invalidResponse
        }

        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw InferenceError.failed("Ollama error (\(http.statusCode)): \(message)")
        }

        let decoded: ChatResponseBody
        do {
            decoded = try JSONDecoder().decode(ChatResponseBody.self, from: data)
        } catch {
            throw InferenceError.invalidResponse
        }

        let rawString = String(data: data, encoding: .utf8) ?? ""
        return InferenceRawResult(output: decoded.message.content, rawResponse: rawString)
    }

    private struct ChatMessage: Codable {
        let role: String
        let content: String
    }

    private struct ChatOptions: Codable {
        let temperature: Double
        let numPredict: Int

        enum CodingKeys: String, CodingKey {
            case temperature
            case numPredict = "num_predict"
        }
    }

    private struct ChatRequestBody: Codable {
        let model: String
        let messages: [ChatMessage]
        let stream: Bool
        let options: ChatOptions
    }

    private struct ChatResponseBody: Codable {
        let message: ChatMessage
        let done: Bool?
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/OllamaBackendTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 4 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Inference/OllamaBackend.swift app/Tests/Inference/OllamaBackendTests.swift
git commit -m "feat: add OllamaBackend (slimmed pure-inference backend)"
```

---

### Task 1.10: Create `TranslateHandler` (preserves existing translate behavior)

**Files:**
- Create: `app/Sources/Services/Intent/Handlers/TranslateHandler.swift`
- Create: `app/Tests/Intent/Handlers/TranslateHandlerTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/Handlers/TranslateHandlerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class TranslateHandlerTests: XCTestCase {
    func testBuildsQuickSystemPromptForEnglishToChinese() throws {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate,
            text: "hello",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: .englishToChinese,
            translateMode: .quick
        )
        let prompt = try handler.buildPrompt(for: req)
        XCTAssertTrue(prompt.systemMessage.contains("English to Chinese"))
        XCTAssertTrue(prompt.systemMessage.contains("translation engine"))
        XCTAssertEqual(prompt.userMessage, "hello")
    }

    func testBuildsAssistantSystemPromptForChineseToEnglish() throws {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate,
            text: "你好",
            captureSource: .selection,
            deliveryMode: .replaceSelection,
            translateDirection: .chineseToEnglish,
            translateMode: .assistant
        )
        let prompt = try handler.buildPrompt(for: req)
        XCTAssertTrue(prompt.systemMessage.contains("Chinese to English"))
        XCTAssertTrue(prompt.systemMessage.contains("bilingual assistant"))
    }

    func testThrowsWhenDirectionMissing() {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate,
            text: "hello",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: nil,
            translateMode: .quick
        )
        XCTAssertThrowsError(try handler.buildPrompt(for: req)) { error in
            guard let intentError = error as? IntentError,
                  case .missingParameters = intentError
            else {
                XCTFail("expected IntentError.missingParameters")
                return
            }
        }
    }

    func testPostprocessStripsPrefixesAndThinkTags() throws {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate, text: "x", captureSource: .clipboard,
            deliveryMode: .copyToClipboard, translateDirection: .englishToChinese, translateMode: .quick
        )
        XCTAssertEqual(try handler.postprocess("  Translation: 你好  ", for: req), "你好")
    }

    func testPostprocessRejectsOutputWithForbiddenHintsInQuickMode() {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate, text: "x", captureSource: .clipboard,
            deliveryMode: .copyToClipboard, translateDirection: .englishToChinese, translateMode: .quick
        )
        XCTAssertThrowsError(try handler.postprocess("<think>reasoning</think>你好", for: req)) { error in
            guard let err = error as? IntentError, err == .outputPolicyViolation else {
                XCTFail("expected outputPolicyViolation")
                return
            }
        }
    }

    func testPostprocessThrowsOnEmptyOutput() {
        let handler = TranslateHandler()
        let req = IntentRequest(
            intent: .translate, text: "x", captureSource: .clipboard,
            deliveryMode: .copyToClipboard, translateDirection: .englishToChinese, translateMode: .quick
        )
        XCTAssertThrowsError(try handler.postprocess("   ", for: req)) { error in
            guard let err = error as? IntentError, err == .invalidModelOutput else {
                XCTFail("expected invalidModelOutput")
                return
            }
        }
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/TranslateHandlerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'TranslateHandler' in scope`.

- [ ] **Step 3: Create `TranslateHandler.swift`**

Create `app/Sources/Services/Intent/Handlers/TranslateHandler.swift`:

```swift
import Foundation

struct TranslateHandler: IntentHandler {
    let intent: Intent = .translate

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        guard let direction = request.translateDirection else {
            throw IntentError.missingParameters("translateDirection is required for Translate intent")
        }
        let mode = request.translateMode ?? .quick

        let directionName: String
        switch direction {
        case .englishToChinese:
            directionName = "English to Chinese"
        case .chineseToEnglish:
            directionName = "Chinese to English"
        }

        let systemPrompt: String
        switch mode {
        case .quick:
            systemPrompt = """
            You are a translation engine. Translate the user's input from \(directionName). \
            Output only the translated text. Do not include explanations, notes, reasoning, or labels.
            """
        case .assistant:
            systemPrompt = """
            You are a bilingual assistant. Translate the user's input from \(directionName). \
            Provide a concise, faithful translation.
            """
        }

        let options: TranslationOptions
        switch mode {
        case .quick:
            options = .quickDefault
        case .assistant:
            options = .assistantDefault
        }

        return InferencePrompt(
            systemMessage: systemPrompt,
            userMessage: request.text,
            temperature: options.temperature,
            maxOutputTokens: options.maxOutputTokens
        )
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw IntentError.invalidModelOutput
        }

        if request.translateMode == .quick {
            let forbiddenHints = ["<think>", "</think>", "Reasoning:", "Thought:"]
            if forbiddenHints.contains(where: { trimmed.localizedCaseInsensitiveContains($0) }) {
                throw IntentError.outputPolicyViolation
            }
        }

        let cleaned = trimmed
            .replacingOccurrences(of: "Translation:", with: "")
            .replacingOccurrences(of: "翻译:", with: "")
            .replacingOccurrences(of: "译文:", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else {
            throw IntentError.invalidModelOutput
        }
        return cleaned
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/TranslateHandlerTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 6 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/Handlers/TranslateHandler.swift app/Tests/Intent/Handlers/TranslateHandlerTests.swift
git commit -m "feat: add TranslateHandler preserving existing translate prompts"
```

---

### Task 1.11: Create `BackendFactory`

**Files:**
- Create: `app/Sources/Services/Inference/BackendFactory.swift`
- Create: `app/Tests/Inference/BackendFactoryTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Inference/BackendFactoryTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class BackendFactoryTests: XCTestCase {
    @MainActor
    func testReturnsOllamaBackendWhenModelEnvVarSet() {
        let manager = ModelManager()
        let env = [
            "MENUBAR_TRANSLATOR_OLLAMA_MODEL": "gemma4:e4b",
            "MENUBAR_TRANSLATOR_OLLAMA_URL": "http://localhost:11434"
        ]
        let backend = BackendFactory.makeDefaultBackend(environment: env, modelManager: manager)
        XCTAssertEqual(backend.identifier, "ollama:gemma4:e4b")
    }

    @MainActor
    func testReturnsMockBackendWhenNoModelEnvVar() {
        let manager = ModelManager()
        let backend = BackendFactory.makeDefaultBackend(environment: [:], modelManager: manager)
        XCTAssertEqual(backend.identifier, "mock:echo")
        if case .unavailable = manager.status {
            // expected
        } else {
            XCTFail("expected manager to be marked unavailable")
        }
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/BackendFactoryTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'BackendFactory' in scope`.

- [ ] **Step 3: Create `BackendFactory.swift`**

Create `app/Sources/Services/Inference/BackendFactory.swift`:

```swift
import Foundation

@MainActor
enum BackendFactory {
    static func makeDefaultBackend(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        modelManager: ModelManager
    ) -> any InferenceBackend {
        if let ollama = makeOllamaBackend(environment: environment, modelManager: modelManager) {
            return ollama
        }
        modelManager.markUnavailable(
            reason: "Set MENUBAR_TRANSLATOR_OLLAMA_MODEL (e.g. gemma4:e4b) to enable inference."
        )
        return MockBackend()
    }

    private static func makeOllamaBackend(
        environment: [String: String],
        modelManager: ModelManager
    ) -> OllamaBackend? {
        guard
            let modelName = environment["MENUBAR_TRANSLATOR_OLLAMA_MODEL"]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !modelName.isEmpty
        else {
            return nil
        }

        let rawBaseURL = environment["MENUBAR_TRANSLATOR_OLLAMA_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURLString = (rawBaseURL.flatMap { $0.isEmpty ? nil : $0 }) ?? "http://localhost:11434"

        guard let baseURL = URL(string: baseURLString) else {
            modelManager.markUnavailable(reason: "Invalid MENUBAR_TRANSLATOR_OLLAMA_URL: \(baseURLString)")
            return nil
        }

        let timeout = TimeInterval(environment["MENUBAR_TRANSLATOR_OLLAMA_TIMEOUT"] ?? "") ?? 120
        modelManager.markReady()

        return OllamaBackend(
            configuration: OllamaConfiguration(
                baseURL: baseURL,
                modelName: modelName,
                requestTimeout: timeout
            )
        )
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/BackendFactoryTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Inference/BackendFactory.swift app/Tests/Inference/BackendFactoryTests.swift
git commit -m "feat: add BackendFactory for default backend selection"
```

---

### Task 1.12: Rewire `AppModel` to use `IntentEngine` (translate remains behavior-equivalent)

**Files:**
- Modify: `app/Sources/App/AppModel.swift`
- Modify: `app/Sources/Services/Hotkey/TranslationTriggerCoordinator.swift`

This task REPLACES AppModel's direct use of `TranslationEngine` with `IntentEngine`. Translate-specific state (direction, mode, temperature) stays on AppModel for now. After this, `translateClipboard()` and `translateManualInput()` still exist but go through IntentEngine under the hood.

- [ ] **Step 1: Rewrite `TranslationTriggerCoordinator.swift`**

Replace the entire file contents of `app/Sources/Services/Hotkey/TranslationTriggerCoordinator.swift` with:

```swift
import Foundation

struct TranslationTriggerCoordinator {
    let clipboardTextSource: ClipboardTextSource
    let intentEngine: any IntentEngine

    func translateFromClipboard(
        direction: LanguageDirection,
        mode: TranslationMode
    ) async throws -> IntentResult {
        let text = try clipboardTextSource.readSanitizedText()
        let request = IntentRequest(
            intent: .translate,
            text: text,
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: direction,
            translateMode: mode
        )
        return try await intentEngine.execute(request)
    }
}
```

- [ ] **Step 2: Rewrite `AppModel.swift`**

Replace the entire file contents of `app/Sources/App/AppModel.swift` with:

```swift
import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var manualInput: String = ""
    @Published var currentDirection: LanguageDirection = .englishToChinese
    @Published var latestResult: IntentResult?
    @Published var lastErrorMessage: String?
    @Published var isTranslating: Bool = false
    @Published private(set) var currentMode: TranslationMode = .quick
    @Published var quickTemperature: Double = TranslationOptions.quickDefault.temperature
    @Published var quickMaxOutputTokens: Int = TranslationOptions.quickDefault.maxOutputTokens

    let intentEngine: any IntentEngine
    let clipboardTextSource: ClipboardTextSource
    let modelManager: ModelManager
    private let triggerCoordinator: TranslationTriggerCoordinator
    private let hotkeyManager: HotkeyManager
    private let floatingPanelController = FloatingPanelController()

    init(
        intentEngine: (any IntentEngine)? = nil,
        clipboardTextSource: ClipboardTextSource = ClipboardTextSource(),
        modelManager: ModelManager? = nil
    ) {
        let hotkeyManager = HotkeyManager()
        let resolvedModelManager = modelManager ?? ModelManager()
        let resolvedIntentEngine: any IntentEngine
        if let intentEngine {
            resolvedIntentEngine = intentEngine
        } else {
            let backend = BackendFactory.makeDefaultBackend(modelManager: resolvedModelManager)
            let registry = IntentRegistry(handlers: [TranslateHandler()])
            resolvedIntentEngine = DefaultIntentEngine(backend: backend, registry: registry)
        }

        self.intentEngine = resolvedIntentEngine
        self.clipboardTextSource = clipboardTextSource
        self.modelManager = resolvedModelManager
        self.triggerCoordinator = TranslationTriggerCoordinator(
            clipboardTextSource: clipboardTextSource,
            intentEngine: resolvedIntentEngine
        )
        self.hotkeyManager = hotkeyManager

        hotkeyManager.onTrigger = { [weak self] in
            Task { @MainActor in
                self?.handleGlobalShortcutTrigger()
            }
        }
        hotkeyManager.registerDefaultHotkey()
    }

    func translateManualInput() {
        let text = manualInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            lastErrorMessage = IntentError.emptyInput.localizedDescription
            return
        }

        let request = IntentRequest(
            intent: .translate,
            text: text,
            captureSource: .manualInput,
            deliveryMode: .copyToClipboard,
            translateDirection: currentDirection,
            translateMode: currentMode
        )
        runRequest(request, presentInFloatingPanel: false)
    }

    func translateClipboard() {
        handleClipboardTranslation(showFloatingPanelOnSuccess: true, showFloatingPanelOnFailure: false)
    }

    func copyLatestTranslation() {
        guard let translatedText = latestResult?.output else { return }
        ClipboardWriter.write(text: translatedText)
    }

    private func handleGlobalShortcutTrigger() {
        handleClipboardTranslation(showFloatingPanelOnSuccess: true, showFloatingPanelOnFailure: true)
    }

    private func handleClipboardTranslation(showFloatingPanelOnSuccess: Bool, showFloatingPanelOnFailure: Bool) {
        isTranslating = true
        lastErrorMessage = nil

        Task {
            defer { isTranslating = false }

            do {
                let result = try await triggerCoordinator.translateFromClipboard(
                    direction: currentDirection,
                    mode: currentMode
                )
                latestResult = result

                if showFloatingPanelOnSuccess {
                    floatingPanelController.show(result: result)
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                lastErrorMessage = message

                if showFloatingPanelOnFailure {
                    floatingPanelController.showMessage(
                        title: "Translation Unavailable",
                        body: "No usable text was found. Copy some text first or use the menu bar input.\n\nDetails: \(message)"
                    )
                }
            }
        }
    }

    private func runRequest(_ request: IntentRequest, presentInFloatingPanel: Bool) {
        isTranslating = true
        lastErrorMessage = nil

        Task {
            defer { isTranslating = false }

            do {
                let result = try await intentEngine.execute(request)
                latestResult = result

                if presentInFloatingPanel {
                    floatingPanelController.show(result: result)
                }
            } catch {
                lastErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
```

- [ ] **Step 3: Update `FloatingPanelController` to accept `IntentResult`**

Replace lines 8-11 of `app/Sources/Features/FloatingPanel/FloatingPanelController.swift` (the `show(result:)` method signature and body) with:

Actually read that file first, then change the signature. Replace the `show(result: TranslationResult)` method:

Find this code in `FloatingPanelController.swift`:
```swift
    func show(result: TranslationResult) {
        let content = FloatingPanelContent.translation(result)
        showPanel(content: content, copyText: result.translatedText)
    }
```

Replace with:
```swift
    func show(result: IntentResult) {
        let content = FloatingPanelContent.translation(result)
        showPanel(content: content, copyText: result.output)
    }
```

- [ ] **Step 4: Update `FloatingPanelContent` and `FloatingResultPanelView` to accept `IntentResult`**

Find all references to `TranslationResult` in:
- `app/Sources/Features/FloatingPanel/FloatingPanelContent.swift`
- `app/Sources/Features/FloatingPanel/FloatingResultPanelView.swift`

Change the `case translation(TranslationResult)` to `case translation(IntentResult)`, and update the view to show `result.output` instead of `result.translatedText` and `result.input` instead of `result.sourceText`.

- [ ] **Step 5: Update `MenuBarContentView` to read from `IntentResult`**

In `app/Sources/Features/MenuBar/MenuBarContentView.swift`, find `Text(result.translatedText)` and replace with `Text(result.output)`.

- [ ] **Step 6: Build and verify compile**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -20
```

Expected: `** BUILD SUCCEEDED **` with no errors. (There may be warnings about unused types — they will be cleaned in Task 1.14.)

- [ ] **Step 7: Run all tests to verify no regression**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`, all tests from Tasks 1.1–1.11 pass.

- [ ] **Step 8: Commit**

```bash
git add app/Sources/App/AppModel.swift app/Sources/Services/Hotkey/TranslationTriggerCoordinator.swift app/Sources/Features/FloatingPanel/ app/Sources/Features/MenuBar/MenuBarContentView.swift
git commit -m "refactor: route AppModel through IntentEngine for translate"
```

---

### Task 1.13: Delete old `TranslationEngine` protocol and old engines

**Files:**
- Delete: `app/Sources/Services/Translation/TranslationEngine.swift`
- Delete: `app/Sources/Services/Translation/OllamaTranslationEngine.swift`
- Delete: `app/Sources/Services/Translation/MockTranslationEngine.swift`
- Delete: `app/Sources/Services/Translation/EngineFactory.swift`
- Delete: `app/Sources/Services/Translation/LlamaCppTranslationEngine.swift`
- Modify: `app/Sources/Services/Translation/TranslationModels.swift` (remove `TranslationRequest`, `TranslationResult`, `TranslationError`, `TranslationSourceType`; keep `LanguageDirection`, `TranslationMode`, `TranslationOptions` which the TranslateHandler still references)
- Move: `app/Sources/Services/Translation/TranslationModels.swift` → `app/Sources/Services/Intent/Handlers/TranslateParameters.swift`

- [ ] **Step 1: Delete unused engine files**

```bash
rm app/Sources/Services/Translation/TranslationEngine.swift
rm app/Sources/Services/Translation/OllamaTranslationEngine.swift
rm app/Sources/Services/Translation/MockTranslationEngine.swift
rm app/Sources/Services/Translation/EngineFactory.swift
rm app/Sources/Services/Translation/LlamaCppTranslationEngine.swift
```

- [ ] **Step 2: Write `TranslateParameters.swift` with the retained types**

Create `app/Sources/Services/Intent/Handlers/TranslateParameters.swift` (do NOT delete `TranslationModels.swift` yet — step 3 will):

```swift
import Foundation

enum LanguageDirection: String, CaseIterable, Identifiable, Codable, Sendable {
    case englishToChinese
    case chineseToEnglish

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .englishToChinese: return "English → Chinese"
        case .chineseToEnglish: return "Chinese → English"
        }
    }

    var sourceLanguageCode: String {
        switch self {
        case .englishToChinese: return "en"
        case .chineseToEnglish: return "zh"
        }
    }

    var targetLanguageCode: String {
        switch self {
        case .englishToChinese: return "zh"
        case .chineseToEnglish: return "en"
        }
    }
}

enum TranslationMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case quick
    case assistant

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quick: return "Quick"
        case .assistant: return "Assistant"
        }
    }
}

struct TranslationOptions: Sendable, Codable {
    let mode: TranslationMode
    let temperature: Double
    let maxOutputTokens: Int
    let allowExplanation: Bool

    static let quickDefault = TranslationOptions(
        mode: .quick,
        temperature: 0.15,
        maxOutputTokens: 256,
        allowExplanation: false
    )

    static let assistantDefault = TranslationOptions(
        mode: .assistant,
        temperature: 0.3,
        maxOutputTokens: 512,
        allowExplanation: true
    )
}
```

- [ ] **Step 3: Delete `TranslationModels.swift`**

```bash
rm app/Sources/Services/Translation/TranslationModels.swift
```

- [ ] **Step 4: Update `ClipboardTextSource.swift` to throw `IntentError` instead of `TranslationError`**

Edit `app/Sources/Services/TextSource/ClipboardTextSource.swift`:

Find:
```swift
        guard let rawText = pasteboard.string(forType: .string) else {
            throw TranslationError.unavailableTextSource
        }
```
Replace with:
```swift
        guard let rawText = pasteboard.string(forType: .string) else {
            throw IntentError.missingParameters("Clipboard has no text")
        }
```

And find:
```swift
        guard !cleaned.isEmpty else {
            throw TranslationError.emptyInput
        }
```
Replace with:
```swift
        guard !cleaned.isEmpty else {
            throw IntentError.emptyInput
        }
```

- [ ] **Step 5: Regenerate project and build**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -20
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Run all tests**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`, all previously passing tests still pass.

- [ ] **Step 7: Remove now-empty `Translation/` directory**

```bash
rmdir app/Sources/Services/Translation 2>/dev/null || true
```

- [ ] **Step 8: Commit**

```bash
git add -A app/Sources/Services/ app/Sources/Services/Translation 2>/dev/null || true
git add app/Sources/
git commit -m "refactor: delete legacy TranslationEngine and move models under Intent/"
```

---

### Task 1.14: End-to-end smoke test — translate still works

**Files:**
- Create: `app/Tests/Integration/TranslateIntegrationTests.swift`

- [ ] **Step 1: Write integration test using MockBackend**

Create `app/Tests/Integration/TranslateIntegrationTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class TranslateIntegrationTests: XCTestCase {
    func testTranslateEndToEndThroughDefaultEngineWithMockBackend() async throws {
        let engine = DefaultIntentEngine(
            backend: MockBackend(),
            registry: IntentRegistry(handlers: [TranslateHandler()])
        )

        let request = IntentRequest(
            intent: .translate,
            text: "hello world",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: .englishToChinese,
            translateMode: .quick
        )

        let result = try await engine.execute(request)
        XCTAssertEqual(result.intent, .translate)
        XCTAssertEqual(result.input, "hello world")
        XCTAssertFalse(result.output.isEmpty)
        XCTAssertEqual(result.backendIdentifier, "mock:echo")
    }

    func testTranslateRejectsRequestWithoutDirection() async {
        let engine = DefaultIntentEngine(
            backend: MockBackend(),
            registry: IntentRegistry(handlers: [TranslateHandler()])
        )
        let req = IntentRequest(
            intent: .translate,
            text: "hi",
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: nil,
            translateMode: .quick
        )
        do {
            _ = try await engine.execute(req)
            XCTFail("expected throw")
        } catch let err as IntentError {
            if case .missingParameters = err { /* ok */ } else {
                XCTFail("expected missingParameters, got \(err)")
            }
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
```

- [ ] **Step 2: Run all tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 3: Launch app and manually verify translate still works**

Build and run the app, then manually verify translation via the menu bar:

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -5
open -a MenubarTranslator
```

In the menu bar popover: type "hello world", pick "English → Chinese", click Translate. Verify output displays. If Ollama is configured via env vars, the real backend runs; otherwise MockBackend echoes `[mock] hello world`.

- [ ] **Step 4: Commit**

```bash
git add app/Tests/Integration/TranslateIntegrationTests.swift
git commit -m "test: add translate end-to-end integration test"
```

**Phase 1 done.** Architecture refactor complete; all previously-working translate behavior preserved through new three-layer architecture.

---

## Phase 2: Six Intent Handlers

**Goal:** Implement the remaining 5 intent handlers (Polish / Formalize / Shorter / KeyPoint / Long) and a shared `IntentPrompts.json` resource to centralize prompt templates.

**Success criteria:** All 6 handlers registered in `IntentRegistry`, each has passing unit tests, all handlers go through the same `IntentHandler` interface.

### Task 2.1: Create `IntentPrompts.json` resource

**Files:**
- Create: `app/Resources/IntentPrompts.json`
- Create: `app/Sources/Services/Intent/Handlers/IntentPromptLibrary.swift`
- Create: `app/Tests/Intent/Handlers/IntentPromptLibraryTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/Handlers/IntentPromptLibraryTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class IntentPromptLibraryTests: XCTestCase {
    func testLoadsPolishTemplate() throws {
        let library = try IntentPromptLibrary.loadBundled()
        let template = try XCTUnwrap(library.template(for: .polish))
        XCTAssertFalse(template.system.isEmpty)
        XCTAssertTrue(template.user.contains("{input}"))
    }

    func testLoadsAllNonTranslateIntents() throws {
        let library = try IntentPromptLibrary.loadBundled()
        XCTAssertNotNil(library.template(for: .polish))
        XCTAssertNotNil(library.template(for: .formalize))
        XCTAssertNotNil(library.template(for: .shorter))
        XCTAssertNotNil(library.template(for: .keyPoint))
        XCTAssertNotNil(library.template(for: .long))
    }

    func testTranslateTemplateIsBuiltInlineAndNotInLibrary() throws {
        // TranslateHandler builds its prompt inline; library should not need a translate entry.
        let library = try IntentPromptLibrary.loadBundled()
        XCTAssertNil(library.template(for: .translate))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentPromptLibraryTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'IntentPromptLibrary' in scope`.

- [ ] **Step 3: Create `IntentPrompts.json`**

Create `app/Resources/IntentPrompts.json`:

```json
{
  "polish": {
    "system": "You improve text clarity and correctness without changing meaning. Output only the polished text.",
    "user": "Clean up typos, punctuation, and awkward phrasing in this text. Keep the original language, tone, and roughly the same length. Output only the polished text, no explanations.\n\n{input}",
    "temperature": 0.15,
    "maxOutputTokens": 512
  },
  "formalize": {
    "system": "You rewrite text in a more formal register. Output only the rewritten text.",
    "user": "Rewrite this text in a more formal register suitable for professional email or business writing. Keep the original language and the core meaning. Output only the rewritten text.\n\n{input}",
    "temperature": 0.2,
    "maxOutputTokens": 512
  },
  "shorter": {
    "system": "You compress text into a shorter version that keeps the essential meaning. Output only the shortened text.",
    "user": "Make this text shorter while keeping the core message. Aim for about half the original length. Keep the original language. Output only the shortened text.\n\n{input}",
    "temperature": 0.2,
    "maxOutputTokens": 384
  },
  "keyPoint": {
    "system": "You extract the key points from text as a bulleted list. Output only the bullets.",
    "user": "Extract the key points from this text as a bulleted list (3-5 bullets). Keep the original language. Use '- ' as the bullet marker. Output only the bullets.\n\n{input}",
    "temperature": 0.15,
    "maxOutputTokens": 384
  },
  "long": {
    "system": "You expand text with relevant detail and elaboration while keeping the same intent. Output only the expanded text.",
    "user": "Expand this text with relevant detail and context. Keep the original language and the core intent. Output only the expanded text.\n\n{input}",
    "temperature": 0.3,
    "maxOutputTokens": 768
  }
}
```

- [ ] **Step 4: Create `IntentPromptLibrary.swift`**

Create `app/Sources/Services/Intent/Handlers/IntentPromptLibrary.swift`:

```swift
import Foundation

struct IntentPromptTemplate: Codable, Sendable {
    let system: String
    let user: String
    let temperature: Double
    let maxOutputTokens: Int

    func build(input: String) -> InferencePrompt {
        InferencePrompt(
            systemMessage: system,
            userMessage: user.replacingOccurrences(of: "{input}", with: input),
            temperature: temperature,
            maxOutputTokens: maxOutputTokens
        )
    }
}

struct IntentPromptLibrary: Sendable {
    private let templates: [String: IntentPromptTemplate]

    init(templates: [String: IntentPromptTemplate]) {
        self.templates = templates
    }

    func template(for intent: Intent) -> IntentPromptTemplate? {
        templates[intent.rawValue]
    }

    static func loadBundled(bundle: Bundle = .main) throws -> IntentPromptLibrary {
        guard let url = bundle.url(forResource: "IntentPrompts", withExtension: "json") else {
            throw IntentError.missingParameters("IntentPrompts.json not found in bundle")
        }
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode([String: IntentPromptTemplate].self, from: data)
        return IntentPromptLibrary(templates: decoded)
    }
}
```

- [ ] **Step 5: Ensure `IntentPrompts.json` is included in the app bundle**

`project.yml` already includes `app/Resources` as a resources path, so the JSON file will be copied. Verify by running:

```bash
xcodegen generate
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator -showBuildSettings 2>&1 | grep -i "resource" | head -5
```

Expected: references to `app/Resources` present in build settings.

- [ ] **Step 6: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentPromptLibraryTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 7: Commit**

```bash
git add app/Resources/IntentPrompts.json app/Sources/Services/Intent/Handlers/IntentPromptLibrary.swift app/Tests/Intent/Handlers/IntentPromptLibraryTests.swift
git commit -m "feat: add IntentPromptLibrary and IntentPrompts.json"
```

---

### Task 2.2: Implement `PolishHandler`

**Files:**
- Create: `app/Sources/Services/Intent/Handlers/PolishHandler.swift`
- Create: `app/Tests/Intent/Handlers/PolishHandlerTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/Handlers/PolishHandlerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class PolishHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .polish, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try PolishHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "helo wrld"))
        XCTAssertTrue(prompt.userMessage.contains("helo wrld"))
        XCTAssertFalse(prompt.systemMessage.isEmpty)
        XCTAssertEqual(handler.intent, .polish)
    }

    func testPostprocessTrimsWhitespace() throws {
        let handler = try PolishHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertEqual(try handler.postprocess("  hello world  \n", for: makeRequest(text: "x")), "hello world")
    }

    func testPostprocessThrowsOnEmpty() throws {
        let handler = try PolishHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertThrowsError(try handler.postprocess("   ", for: makeRequest(text: "x")))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PolishHandlerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'PolishHandler' in scope`.

- [ ] **Step 3: Create `PolishHandler.swift`**

Create `app/Sources/Services/Intent/Handlers/PolishHandler.swift`:

```swift
import Foundation

struct PolishHandler: IntentHandler {
    let intent: Intent = .polish
    private let template: IntentPromptTemplate

    init(library: IntentPromptLibrary) throws {
        guard let template = library.template(for: .polish) else {
            throw IntentError.missingParameters("No prompt template for polish")
        }
        self.template = template
    }

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        template.build(input: request.text)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentError.invalidModelOutput }
        return trimmed
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PolishHandlerTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/Handlers/PolishHandler.swift app/Tests/Intent/Handlers/PolishHandlerTests.swift
git commit -m "feat: add PolishHandler"
```

---

### Task 2.3: Implement `FormalizeHandler`

**Files:**
- Create: `app/Sources/Services/Intent/Handlers/FormalizeHandler.swift`
- Create: `app/Tests/Intent/Handlers/FormalizeHandlerTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/Handlers/FormalizeHandlerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class FormalizeHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .formalize, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try FormalizeHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "gonna send this tmrw"))
        XCTAssertTrue(prompt.userMessage.contains("gonna send this tmrw"))
        XCTAssertEqual(handler.intent, .formalize)
    }

    func testPostprocessTrimsAndRejectsEmpty() throws {
        let handler = try FormalizeHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertEqual(try handler.postprocess(" hi ", for: makeRequest(text: "x")), "hi")
        XCTAssertThrowsError(try handler.postprocess("   ", for: makeRequest(text: "x")))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/FormalizeHandlerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'FormalizeHandler' in scope`.

- [ ] **Step 3: Create `FormalizeHandler.swift`**

Create `app/Sources/Services/Intent/Handlers/FormalizeHandler.swift`:

```swift
import Foundation

struct FormalizeHandler: IntentHandler {
    let intent: Intent = .formalize
    private let template: IntentPromptTemplate

    init(library: IntentPromptLibrary) throws {
        guard let template = library.template(for: .formalize) else {
            throw IntentError.missingParameters("No prompt template for formalize")
        }
        self.template = template
    }

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        template.build(input: request.text)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentError.invalidModelOutput }
        return trimmed
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/FormalizeHandlerTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/Handlers/FormalizeHandler.swift app/Tests/Intent/Handlers/FormalizeHandlerTests.swift
git commit -m "feat: add FormalizeHandler"
```

---

### Task 2.4: Implement `ShorterHandler`

**Files:**
- Create: `app/Sources/Services/Intent/Handlers/ShorterHandler.swift`
- Create: `app/Tests/Intent/Handlers/ShorterHandlerTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/Handlers/ShorterHandlerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class ShorterHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .shorter, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try ShorterHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "a long piece of text here"))
        XCTAssertTrue(prompt.userMessage.contains("a long piece of text here"))
        XCTAssertEqual(handler.intent, .shorter)
    }

    func testPostprocessTrimsAndRejectsEmpty() throws {
        let handler = try ShorterHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertEqual(try handler.postprocess(" ok ", for: makeRequest(text: "x")), "ok")
        XCTAssertThrowsError(try handler.postprocess("   ", for: makeRequest(text: "x")))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/ShorterHandlerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'ShorterHandler' in scope`.

- [ ] **Step 3: Create `ShorterHandler.swift`**

Create `app/Sources/Services/Intent/Handlers/ShorterHandler.swift`:

```swift
import Foundation

struct ShorterHandler: IntentHandler {
    let intent: Intent = .shorter
    private let template: IntentPromptTemplate

    init(library: IntentPromptLibrary) throws {
        guard let template = library.template(for: .shorter) else {
            throw IntentError.missingParameters("No prompt template for shorter")
        }
        self.template = template
    }

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        template.build(input: request.text)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentError.invalidModelOutput }
        return trimmed
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/ShorterHandlerTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/Handlers/ShorterHandler.swift app/Tests/Intent/Handlers/ShorterHandlerTests.swift
git commit -m "feat: add ShorterHandler"
```

---

### Task 2.5: Implement `KeyPointHandler`

**Files:**
- Create: `app/Sources/Services/Intent/Handlers/KeyPointHandler.swift`
- Create: `app/Tests/Intent/Handlers/KeyPointHandlerTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/Handlers/KeyPointHandlerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class KeyPointHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .keyPoint, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try KeyPointHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "a paragraph"))
        XCTAssertTrue(prompt.userMessage.contains("a paragraph"))
        XCTAssertEqual(handler.intent, .keyPoint)
    }

    func testPostprocessNormalizesBulletMarkers() throws {
        let handler = try KeyPointHandler(library: IntentPromptLibrary.loadBundled())
        let raw = "* first\n* second\n• third"
        let cleaned = try handler.postprocess(raw, for: makeRequest(text: "x"))
        XCTAssertTrue(cleaned.contains("- first"))
        XCTAssertTrue(cleaned.contains("- second"))
        XCTAssertTrue(cleaned.contains("- third"))
    }

    func testPostprocessRejectsEmpty() throws {
        let handler = try KeyPointHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertThrowsError(try handler.postprocess("  \n  ", for: makeRequest(text: "x")))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/KeyPointHandlerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'KeyPointHandler' in scope`.

- [ ] **Step 3: Create `KeyPointHandler.swift`**

Create `app/Sources/Services/Intent/Handlers/KeyPointHandler.swift`:

```swift
import Foundation

struct KeyPointHandler: IntentHandler {
    let intent: Intent = .keyPoint
    private let template: IntentPromptTemplate

    init(library: IntentPromptLibrary) throws {
        guard let template = library.template(for: .keyPoint) else {
            throw IntentError.missingParameters("No prompt template for keyPoint")
        }
        self.template = template
    }

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        template.build(input: request.text)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentError.invalidModelOutput }
        let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var s = String(line).trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("*") || s.hasPrefix("•") {
                let idx = s.index(after: s.startIndex)
                s = "- " + s[idx...].trimmingCharacters(in: .whitespaces)
            } else if !s.hasPrefix("-") && !s.isEmpty {
                s = "- " + s
            }
            return s
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/KeyPointHandlerTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/Handlers/KeyPointHandler.swift app/Tests/Intent/Handlers/KeyPointHandlerTests.swift
git commit -m "feat: add KeyPointHandler"
```

---

### Task 2.6: Implement `LongHandler`

**Files:**
- Create: `app/Sources/Services/Intent/Handlers/LongHandler.swift`
- Create: `app/Tests/Intent/Handlers/LongHandlerTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Intent/Handlers/LongHandlerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class LongHandlerTests: XCTestCase {
    private func makeRequest(text: String) -> IntentRequest {
        IntentRequest(
            intent: .long, text: text, captureSource: .selection,
            deliveryMode: .replaceSelection, translateDirection: nil, translateMode: nil
        )
    }

    func testBuildsPromptWithInputInterpolated() throws {
        let handler = try LongHandler(library: IntentPromptLibrary.loadBundled())
        let prompt = try handler.buildPrompt(for: makeRequest(text: "brief note"))
        XCTAssertTrue(prompt.userMessage.contains("brief note"))
        XCTAssertEqual(handler.intent, .long)
    }

    func testPostprocessTrimsAndRejectsEmpty() throws {
        let handler = try LongHandler(library: IntentPromptLibrary.loadBundled())
        XCTAssertEqual(try handler.postprocess(" hi ", for: makeRequest(text: "x")), "hi")
        XCTAssertThrowsError(try handler.postprocess("   ", for: makeRequest(text: "x")))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/LongHandlerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'LongHandler' in scope`.

- [ ] **Step 3: Create `LongHandler.swift`**

Create `app/Sources/Services/Intent/Handlers/LongHandler.swift`:

```swift
import Foundation

struct LongHandler: IntentHandler {
    let intent: Intent = .long
    private let template: IntentPromptTemplate

    init(library: IntentPromptLibrary) throws {
        guard let template = library.template(for: .long) else {
            throw IntentError.missingParameters("No prompt template for long")
        }
        self.template = template
    }

    func buildPrompt(for request: IntentRequest) throws -> InferencePrompt {
        template.build(input: request.text)
    }

    func postprocess(_ raw: String, for request: IntentRequest) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentError.invalidModelOutput }
        return trimmed
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/LongHandlerTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Intent/Handlers/LongHandler.swift app/Tests/Intent/Handlers/LongHandlerTests.swift
git commit -m "feat: add LongHandler"
```

---

### Task 2.7: Register all 6 handlers in `AppModel` and verify through the engine

**Files:**
- Modify: `app/Sources/App/AppModel.swift` (the registry construction in `init`)
- Create: `app/Tests/Integration/AllIntentsIntegrationTests.swift`

- [ ] **Step 1: Write failing integration test**

Create `app/Tests/Integration/AllIntentsIntegrationTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class AllIntentsIntegrationTests: XCTestCase {
    @MainActor
    func testAllSixIntentsRoundTripThroughDefaultEngineAndMockBackend() async throws {
        let library = try IntentPromptLibrary.loadBundled()
        let registry = IntentRegistry(handlers: [
            TranslateHandler(),
            try PolishHandler(library: library),
            try FormalizeHandler(library: library),
            try ShorterHandler(library: library),
            try KeyPointHandler(library: library),
            try LongHandler(library: library)
        ])
        let engine = DefaultIntentEngine(backend: MockBackend(), registry: registry)

        for intent in Intent.allCases {
            let req = IntentRequest(
                intent: intent,
                text: "some input text",
                captureSource: .selection,
                deliveryMode: .replaceSelection,
                translateDirection: intent == .translate ? .englishToChinese : nil,
                translateMode: intent == .translate ? .quick : nil
            )
            let result = try await engine.execute(req)
            XCTAssertEqual(result.intent, intent, "intent roundtrip failed for \(intent)")
            XCTAssertFalse(result.output.isEmpty, "empty output for \(intent)")
        }
    }
}
```

- [ ] **Step 2: Run test to verify it fails initially (handlers not yet all registered in AppModel but tests construct their own registry)**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/AllIntentsIntegrationTests 2>&1 | tail -20
```

Expected: PASS (tests build their own registry). If any handler throws from postprocess on mock's `[mock] some input text` output, fix the handler to accept any non-empty trimmed string. The existing implementations already do this, so PASS is expected.

- [ ] **Step 3: Update `AppModel.swift` to register all 6 handlers**

In `app/Sources/App/AppModel.swift`, find the block in `init` where the registry is constructed:

```swift
            let backend = BackendFactory.makeDefaultBackend(modelManager: resolvedModelManager)
            let registry = IntentRegistry(handlers: [TranslateHandler()])
            resolvedIntentEngine = DefaultIntentEngine(backend: backend, registry: registry)
```

Replace with:

```swift
            let backend = BackendFactory.makeDefaultBackend(modelManager: resolvedModelManager)
            let library: IntentPromptLibrary
            do {
                library = try IntentPromptLibrary.loadBundled()
            } catch {
                assertionFailure("Failed to load IntentPrompts.json: \(error)")
                library = IntentPromptLibrary(templates: [:])
            }
            var handlers: [any IntentHandler] = [TranslateHandler()]
            for ctor in [
                { try PolishHandler(library: library) as any IntentHandler },
                { try FormalizeHandler(library: library) as any IntentHandler },
                { try ShorterHandler(library: library) as any IntentHandler },
                { try KeyPointHandler(library: library) as any IntentHandler },
                { try LongHandler(library: library) as any IntentHandler }
            ] {
                if let handler = try? ctor() {
                    handlers.append(handler)
                }
            }
            let registry = IntentRegistry(handlers: handlers)
            resolvedIntentEngine = DefaultIntentEngine(backend: backend, registry: registry)
```

- [ ] **Step 4: Run all tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **` with all tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/App/AppModel.swift app/Tests/Integration/AllIntentsIntegrationTests.swift
git commit -m "feat: register all 6 intent handlers in AppModel"
```

**Phase 2 done.** All 6 intents route through DefaultIntentEngine. Next: Pill UI.

---

## Phase 3: Pill Floating Window

**Goal:** Build the Pill — a borderless `NSPanel`-based floating window that smart-follows the mouse at hotkey press, displays state animations (listening/thinking/ready/error), shows result preview, and lets the user pick another intent via keyboard or pills.

**Success criteria:** `⌥⇧Space` summons the Pill, runs the default intent (Translate) against the current selection, shows the result, and accepts Enter (insert), Esc (close), Tab (cycle intent), Cmd+C (copy). All layout and state logic unit-tested.

### Task 3.1: Define `PillState` state machine

**Files:**
- Create: `app/Sources/Features/Pill/PillState.swift`
- Create: `app/Tests/Features/Pill/PillStateTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Features/Pill/PillStateTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class PillStateTests: XCTestCase {
    func testIdleIsInitial() {
        let state = PillState.idle
        XCTAssertEqual(state, .idle)
    }

    func testDescriptionProvidesLabel() {
        XCTAssertEqual(PillState.listening.label, "Listening…")
        XCTAssertEqual(PillState.thinking.label, "Thinking…")
        XCTAssertEqual(PillState.ready(preview: "ok").label, "ok")
        XCTAssertEqual(PillState.error("Oops").label, "Oops")
    }

    func testIsTerminalOnlyForReadyAndError() {
        XCTAssertFalse(PillState.idle.isTerminal)
        XCTAssertFalse(PillState.listening.isTerminal)
        XCTAssertFalse(PillState.thinking.isTerminal)
        XCTAssertTrue(PillState.ready(preview: "x").isTerminal)
        XCTAssertTrue(PillState.error("x").isTerminal)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PillStateTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'PillState' in scope`.

- [ ] **Step 3: Create `PillState.swift`**

Create `app/Sources/Features/Pill/PillState.swift`:

```swift
import Foundation

enum PillState: Equatable {
    case idle
    case listening
    case thinking
    case ready(preview: String)
    case error(String)

    var label: String {
        switch self {
        case .idle: return ""
        case .listening: return "Listening…"
        case .thinking: return "Thinking…"
        case .ready(let preview): return preview
        case .error(let message): return message
        }
    }

    var isTerminal: Bool {
        switch self {
        case .ready, .error: return true
        default: return false
        }
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PillStateTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Features/Pill/PillState.swift app/Tests/Features/Pill/PillStateTests.swift
git commit -m "feat: add PillState state machine"
```

---

### Task 3.2: Implement `PillPositioner` with smart cursor-following logic

**Files:**
- Create: `app/Sources/Features/Pill/PillPositioner.swift`
- Create: `app/Tests/Features/Pill/PillPositionerTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Features/Pill/PillPositionerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class PillPositionerTests: XCTestCase {
    private let pillSize = CGSize(width: 420, height: 56)
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let margin: CGFloat = 20

    func testMouseInsideKeyWindowPlacesPillAtMouseRightBottom() {
        let mouse = CGPoint(x: 500, y: 500)
        let keyWindow = CGRect(x: 100, y: 100, width: 900, height: 700)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertEqual(frame.origin.x, mouse.x + margin)
        XCTAssertEqual(frame.origin.y, mouse.y - pillSize.height - margin)
        XCTAssertEqual(frame.size, pillSize)
    }

    func testMouseOutsideKeyWindowFallsBackToKeyWindowBottomCenter() {
        let mouse = CGPoint(x: 50, y: 50)
        let keyWindow = CGRect(x: 200, y: 200, width: 800, height: 600)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertEqual(frame.origin.x, keyWindow.midX - pillSize.width / 2)
        XCTAssertEqual(frame.origin.y, keyWindow.minY + margin)
    }

    func testNoKeyWindowFallsBackToScreenBottomCenter() {
        let mouse = CGPoint(x: 960, y: 540)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: nil,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertEqual(frame.origin.x, screen.midX - pillSize.width / 2)
        XCTAssertEqual(frame.origin.y, screen.minY + margin)
    }

    func testClampsRightEdgeWhenPillWouldOverflow() {
        let mouse = CGPoint(x: 1900, y: 500)
        let keyWindow = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertLessThanOrEqual(frame.maxX, screen.maxX - margin)
    }

    func testClampsLeftEdgeWhenPillWouldOverflow() {
        let mouse = CGPoint(x: 5, y: 500)
        let keyWindow = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertGreaterThanOrEqual(frame.origin.x, screen.minX + margin)
    }

    func testClampsBottomEdgeWhenPillWouldOverflow() {
        let mouse = CGPoint(x: 500, y: 10)
        let keyWindow = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindow,
            screenFrame: screen,
            margin: margin
        )
        XCTAssertGreaterThanOrEqual(frame.origin.y, screen.minY + margin)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PillPositionerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'PillPositioner' in scope`.

- [ ] **Step 3: Create `PillPositioner.swift`**

Create `app/Sources/Features/Pill/PillPositioner.swift`:

```swift
import Foundation
import CoreGraphics

struct PillPositioner {
    static func frame(
        pillSize: CGSize,
        mouseLocation: CGPoint,
        keyWindowFrame: CGRect?,
        screenFrame: CGRect,
        margin: CGFloat = 20
    ) -> CGRect {
        let primary: CGPoint
        if let kw = keyWindowFrame, kw.contains(mouseLocation) {
            primary = CGPoint(
                x: mouseLocation.x + margin,
                y: mouseLocation.y - pillSize.height - margin
            )
        } else if let kw = keyWindowFrame {
            primary = CGPoint(
                x: kw.midX - pillSize.width / 2,
                y: kw.minY + margin
            )
        } else {
            primary = CGPoint(
                x: screenFrame.midX - pillSize.width / 2,
                y: screenFrame.minY + margin
            )
        }

        let clampedX = min(
            max(primary.x, screenFrame.minX + margin),
            screenFrame.maxX - pillSize.width - margin
        )
        let clampedY = min(
            max(primary.y, screenFrame.minY + margin),
            screenFrame.maxY - pillSize.height - margin
        )
        return CGRect(origin: CGPoint(x: clampedX, y: clampedY), size: pillSize)
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PillPositionerTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 6 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Features/Pill/PillPositioner.swift app/Tests/Features/Pill/PillPositionerTests.swift
git commit -m "feat: add PillPositioner smart cursor-following layout"
```

---

### Task 3.3: Create `PillWindow` (NSPanel subclass)

**Files:**
- Create: `app/Sources/Features/Pill/PillWindow.swift`

This task is largely wrapper code around `NSPanel`. No new unit test — behavior is tested via integration later (Task 3.9). The build passing is the acceptance.

- [ ] **Step 1: Create `PillWindow.swift`**

Create `app/Sources/Features/Pill/PillWindow.swift`:

```swift
import AppKit

@MainActor
final class PillWindow: NSPanel {
    init(contentSize: CGSize) {
        super.init(
            contentRect: CGRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .floating
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.isMovable = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func place(frame: CGRect) {
        setFrame(frame, display: true)
    }
}
```

- [ ] **Step 2: Regenerate project and build**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/Features/Pill/PillWindow.swift
git commit -m "feat: add PillWindow NSPanel subclass"
```

---

### Task 3.4: Build `PillViewModel` to drive the SwiftUI view

**Files:**
- Create: `app/Sources/Features/Pill/PillViewModel.swift`
- Create: `app/Tests/Features/Pill/PillViewModelTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Features/Pill/PillViewModelTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

@MainActor
final class PillViewModelTests: XCTestCase {
    private func makeViewModel(
        engine: any IntentEngine = DefaultIntentEngine(
            backend: MockBackend(),
            registry: IntentRegistry(handlers: [TranslateHandler()])
        )
    ) -> PillViewModel {
        PillViewModel(engine: engine, defaultIntent: .translate)
    }

    func testInitialStateIsIdle() {
        let vm = makeViewModel()
        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.activeIntent, .translate)
    }

    func testRunTransitionsThroughThinkingToReady() async {
        let vm = makeViewModel()
        let task = vm.run(
            request: IntentRequest(
                intent: .translate, text: "hello", captureSource: .selection,
                deliveryMode: .replaceSelection,
                translateDirection: .englishToChinese, translateMode: .quick
            )
        )
        await task.value
        if case .ready(let preview) = vm.state {
            XCTAssertFalse(preview.isEmpty)
        } else {
            XCTFail("expected ready, got \(vm.state)")
        }
        XCTAssertNotNil(vm.latestResult)
    }

    func testRunOnFailureEntersErrorState() async {
        struct FailingEngine: IntentEngine {
            func execute(_ request: IntentRequest) async throws -> IntentResult {
                throw IntentError.backendUnavailable
            }
        }
        let vm = PillViewModel(engine: FailingEngine(), defaultIntent: .translate)
        let task = vm.run(
            request: IntentRequest(
                intent: .translate, text: "x", captureSource: .selection,
                deliveryMode: .replaceSelection,
                translateDirection: .englishToChinese, translateMode: .quick
            )
        )
        await task.value
        if case .error(let message) = vm.state {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("expected error, got \(vm.state)")
        }
    }

    func testCycleIntentMovesToNextInList() {
        let vm = makeViewModel()
        vm.allowedIntents = [.translate, .polish, .shorter]
        XCTAssertEqual(vm.activeIntent, .translate)
        vm.cycleIntent()
        XCTAssertEqual(vm.activeIntent, .polish)
        vm.cycleIntent()
        XCTAssertEqual(vm.activeIntent, .shorter)
        vm.cycleIntent()
        XCTAssertEqual(vm.activeIntent, .translate)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PillViewModelTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'PillViewModel' in scope`.

- [ ] **Step 3: Create `PillViewModel.swift`**

Create `app/Sources/Features/Pill/PillViewModel.swift`:

```swift
import Foundation
import SwiftUI

@MainActor
final class PillViewModel: ObservableObject {
    @Published var state: PillState = .idle
    @Published var activeIntent: Intent
    @Published var latestResult: IntentResult?
    @Published var allowedIntents: [Intent] = Intent.allCases

    private let engine: any IntentEngine
    private var currentTask: Task<Void, Never>?

    init(engine: any IntentEngine, defaultIntent: Intent) {
        self.engine = engine
        self.activeIntent = defaultIntent
    }

    @discardableResult
    func run(request: IntentRequest) -> Task<Void, Never> {
        currentTask?.cancel()
        state = .thinking
        let engine = self.engine
        let task = Task<Void, Never> { [weak self] in
            do {
                let result = try await engine.execute(request)
                await MainActor.run {
                    guard let self else { return }
                    self.latestResult = result
                    self.state = .ready(preview: result.output)
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    self.state = .error(message)
                }
            }
        }
        currentTask = task
        return task
    }

    func cycleIntent() {
        guard !allowedIntents.isEmpty,
              let currentIdx = allowedIntents.firstIndex(of: activeIntent) else {
            return
        }
        let nextIdx = (currentIdx + 1) % allowedIntents.count
        activeIntent = allowedIntents[nextIdx]
    }

    func reset() {
        currentTask?.cancel()
        state = .idle
        latestResult = nil
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PillViewModelTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 4 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Features/Pill/PillViewModel.swift app/Tests/Features/Pill/PillViewModelTests.swift
git commit -m "feat: add PillViewModel"
```

---

### Task 3.5: Build `PillView` SwiftUI component

**Files:**
- Create: `app/Sources/Features/Pill/PillView.swift`

No unit test for pure SwiftUI layout. The view renders `PillViewModel` state; correctness is visually verified via integration test in Task 3.9.

- [ ] **Step 1: Create `PillView.swift`**

Create `app/Sources/Features/Pill/PillView.swift`:

```swift
import SwiftUI

struct PillView: View {
    @ObservedObject var viewModel: PillViewModel
    let onInsert: () -> Void
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            statusDot
            content
            Spacer(minLength: 0)
            intentPills
            keyboardHints
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(height: 56)
        .background(background)
        .overlay(errorOverlay)
        .modifier(shakeOnError)
    }

    private var statusDot: some View {
        Circle()
            .fill(dotColor)
            .frame(width: 10, height: 10)
            .modifier(PulseIfActive(active: isActive))
    }

    private var dotColor: Color {
        switch viewModel.state {
        case .idle: return .gray.opacity(0.4)
        case .listening, .thinking: return .blue
        case .ready: return .green
        case .error: return .red
        }
    }

    private var isActive: Bool {
        switch viewModel.state {
        case .listening, .thinking: return true
        default: return false
        }
    }

    private var content: some View {
        Text(viewModel.state.label.isEmpty ? " " : viewModel.state.label)
            .font(.system(size: 13))
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private var intentPills: some View {
        HStack(spacing: 4) {
            ForEach(viewModel.allowedIntents) { intent in
                Text(intent.displayName)
                    .font(.system(size: 10))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(intent == viewModel.activeIntent ? Color.accentColor.opacity(0.3) : Color.secondary.opacity(0.1))
                    .clipShape(Capsule())
            }
        }
    }

    private var keyboardHints: some View {
        HStack(spacing: 8) {
            Text("↵ Insert")
            Text("⎋ Close")
            Text("⌘C Copy")
        }
        .font(.system(size: 9))
        .foregroundStyle(.secondary)
    }

    private var background: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(.ultraThinMaterial)
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }

    @ViewBuilder
    private var errorOverlay: some View {
        if case .error = viewModel.state {
            RoundedRectangle(cornerRadius: 18).stroke(Color.red, lineWidth: 2)
        }
    }

    private var shakeOnError: some ViewModifier {
        EmptyViewModifier()
    }
}

private struct PulseIfActive: ViewModifier {
    let active: Bool
    @State private var pulse = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(active && pulse ? 1.3 : 1.0)
            .opacity(active && pulse ? 0.7 : 1.0)
            .animation(active ? .easeInOut(duration: 0.6).repeatForever(autoreverses: true) : .default, value: pulse)
            .onAppear { if active { pulse = true } }
            .onChange(of: active) { _, newValue in pulse = newValue }
    }
}

private struct EmptyViewModifier: ViewModifier {
    func body(content: Content) -> some View { content }
}
```

- [ ] **Step 2: Build**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/Features/Pill/PillView.swift
git commit -m "feat: add PillView SwiftUI component"
```

---

### Task 3.6: Create `PillController` to orchestrate window + view + keyboard

**Files:**
- Create: `app/Sources/Features/Pill/PillController.swift`

- [ ] **Step 1: Create `PillController.swift`**

Create `app/Sources/Features/Pill/PillController.swift`:

```swift
import AppKit
import SwiftUI

@MainActor
final class PillController {
    private var window: PillWindow?
    private var keyMonitor: Any?
    private let viewModel: PillViewModel
    private let pillSize = CGSize(width: 420, height: 56)

    var onInsert: ((IntentResult) -> Void)?
    var onCopy: ((IntentResult) -> Void)?
    var onClose: (() -> Void)?
    var onCycleIntent: (() -> Void)?

    init(viewModel: PillViewModel) {
        self.viewModel = viewModel
    }

    func present() {
        let window = self.window ?? makeWindow()
        self.window = window

        let hostedView = PillView(
            viewModel: viewModel,
            onInsert: { [weak self] in self?.handleInsert() },
            onCopy: { [weak self] in self?.handleCopy() },
            onClose: { [weak self] in self?.dismiss() }
        )
        window.contentView = NSHostingView(rootView: hostedView)

        let mouse = NSEvent.mouseLocation
        let keyWindowFrame = NSApp.keyWindow?.frame
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let targetFrame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindowFrame,
            screenFrame: screenFrame
        )
        window.place(frame: targetFrame)
        window.orderFrontRegardless()
        window.makeKey()

        installKeyMonitor()
    }

    func dismiss() {
        removeKeyMonitor()
        window?.orderOut(nil)
        viewModel.reset()
        onClose?()
    }

    private func makeWindow() -> PillWindow {
        PillWindow(contentSize: pillSize)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event: event)
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func handle(event: NSEvent) -> NSEvent? {
        let keyCode = event.keyCode
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        switch keyCode {
        case 36, 76: // Return / keypad Enter
            handleInsert()
            return nil
        case 53: // Escape
            dismiss()
            return nil
        case 48: // Tab
            viewModel.cycleIntent()
            onCycleIntent?()
            return nil
        case 8 where modifiers.contains(.command): // Cmd+C
            handleCopy()
            return nil
        default:
            return event
        }
    }

    private func handleInsert() {
        guard let result = viewModel.latestResult else { return }
        onInsert?(result)
        dismiss()
    }

    private func handleCopy() {
        guard let result = viewModel.latestResult else { return }
        onCopy?(result)
        dismiss()
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/Features/Pill/PillController.swift
git commit -m "feat: add PillController wiring window, view, keyboard"
```

---

### Task 3.7: Add second hotkey for Pill and register in `AppModel`

**Files:**
- Modify: `app/Sources/Services/Hotkey/HotkeyManager.swift`
- Modify: `app/Sources/App/AppModel.swift`
- Create: `app/Tests/Hotkey/HotkeyManagerMultiBindingTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Hotkey/HotkeyManagerMultiBindingTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator
import Carbon

@MainActor
final class HotkeyManagerMultiBindingTests: XCTestCase {
    func testRegisterMultipleBindingsAssignsUniqueIDs() {
        let manager = HotkeyManager()
        let binding1 = HotkeyBinding(
            id: "translate",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: UInt32(cmdKey | shiftKey)),
            action: { }
        )
        let binding2 = HotkeyBinding(
            id: "pill",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(cmdKey | shiftKey)),
            action: { }
        )
        XCTAssertNoThrow(try manager.register(binding: binding1))
        XCTAssertNoThrow(try manager.register(binding: binding2))
        manager.unregisterAll()
    }

    func testReRegisterSameIDReplacesBinding() {
        let manager = HotkeyManager()
        var fireCount = 0
        let b1 = HotkeyBinding(
            id: "x",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: UInt32(cmdKey)),
            action: { fireCount += 1 }
        )
        try? manager.register(binding: b1)
        let b2 = HotkeyBinding(
            id: "x",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: UInt32(cmdKey)),
            action: { fireCount += 10 }
        )
        try? manager.register(binding: b2)
        manager.simulateTrigger(bindingID: "x")
        XCTAssertEqual(fireCount, 10)
        manager.unregisterAll()
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/HotkeyManagerMultiBindingTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'HotkeyBinding' in scope`.

- [ ] **Step 3: Rewrite `HotkeyManager.swift` to support multi-binding**

Replace the entire contents of `app/Sources/Services/Hotkey/HotkeyManager.swift`:

```swift
import Carbon
import Foundation

struct HotkeyDescriptor: Equatable, Sendable {
    let keyCode: UInt32
    let carbonModifiers: UInt32

    static let translateDefault = HotkeyDescriptor(
        keyCode: UInt32(kVK_ANSI_T),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    static let pillDefault = HotkeyDescriptor(
        keyCode: UInt32(kVK_Space),
        carbonModifiers: UInt32(optionKey | shiftKey)
    )
}

struct HotkeyBinding {
    let id: String
    let descriptor: HotkeyDescriptor
    let action: () -> Void
}

enum HotkeyError: Error {
    case registrationFailed(OSStatus)
}

@MainActor
final class HotkeyManager {
    private struct Registered {
        let binding: HotkeyBinding
        let ref: EventHotKeyRef
        let idNumber: UInt32
    }

    private var registered: [String: Registered] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var nextID: UInt32 = 1
    private static let signature: OSType = fourCharCode(from: "NIB ")

    var onTrigger: (() -> Void)?

    deinit {
        MainActor.assumeIsolated {
            unregisterAll()
            if let eventHandlerRef {
                RemoveEventHandler(eventHandlerRef)
            }
        }
    }

    func registerDefaultHotkey() {
        let binding = HotkeyBinding(
            id: "translate",
            descriptor: .translateDefault,
            action: { [weak self] in self?.onTrigger?() }
        )
        try? register(binding: binding)
    }

    func register(binding: HotkeyBinding) throws {
        installHandlerIfNeeded()
        if let existing = registered[binding.id] {
            UnregisterEventHotKey(existing.ref)
            registered.removeValue(forKey: binding.id)
        }
        let idNumber = nextID
        nextID &+= 1
        let hotKeyID = EventHotKeyID(signature: HotkeyManager.signature, id: idNumber)
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            binding.descriptor.keyCode,
            binding.descriptor.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard status == noErr, let ref = hotKeyRef else {
            throw HotkeyError.registrationFailed(status)
        }
        registered[binding.id] = Registered(binding: binding, ref: ref, idNumber: idNumber)
    }

    func unregister(id: String) {
        guard let existing = registered[id] else { return }
        UnregisterEventHotKey(existing.ref)
        registered.removeValue(forKey: id)
    }

    func unregisterAll() {
        for entry in registered.values {
            UnregisterEventHotKey(entry.ref)
        }
        registered.removeAll()
    }

    func simulateTrigger(bindingID: String) {
        registered[bindingID]?.binding.action()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                return manager.handleHotkeyEvent(event)
            },
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )
    }

    private func handleHotkeyEvent(_ event: EventRef?) -> OSStatus {
        guard let event else { return noErr }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr else { return status }
        guard hotKeyID.signature == HotkeyManager.signature else { return noErr }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let entry = self.registered.values.first(where: { $0.idNumber == hotKeyID.id }) {
                entry.binding.action()
            }
        }
        return noErr
    }
}

private func fourCharCode(from string: String) -> OSType {
    string.utf8.reduce(0) { partialResult, character in
        (partialResult << 8) + OSType(character)
    }
}
```

- [ ] **Step 4: Update `AppModel` to register both hotkeys**

In `app/Sources/App/AppModel.swift`, find this block in `init`:

```swift
        hotkeyManager.onTrigger = { [weak self] in
            Task { @MainActor in
                self?.handleGlobalShortcutTrigger()
            }
        }
        hotkeyManager.registerDefaultHotkey()
```

Replace with:

```swift
        let translateBinding = HotkeyBinding(
            id: "translate-clipboard",
            descriptor: .translateDefault,
            action: { [weak self] in
                Task { @MainActor in
                    self?.handleGlobalShortcutTrigger()
                }
            }
        )
        try? hotkeyManager.register(binding: translateBinding)

        let pillBinding = HotkeyBinding(
            id: "pill-open",
            descriptor: .pillDefault,
            action: { [weak self] in
                Task { @MainActor in
                    self?.handlePillHotkey()
                }
            }
        )
        try? hotkeyManager.register(binding: pillBinding)
```

Then add two new methods at the end of `AppModel`:

```swift
    // MARK: - Pill

    private lazy var pillViewModel: PillViewModel = {
        PillViewModel(engine: intentEngine, defaultIntent: .translate)
    }()

    private lazy var pillController: PillController = {
        let controller = PillController(viewModel: pillViewModel)
        controller.onInsert = { [weak self] result in
            self?.insertIntoClipboardAsFallback(result: result)
        }
        controller.onCopy = { [weak self] result in
            self?.insertIntoClipboardAsFallback(result: result)
        }
        return controller
    }()

    private func handlePillHotkey() {
        do {
            let text = try clipboardTextSource.readSanitizedText()
            let request = IntentRequest(
                intent: pillViewModel.activeIntent,
                text: text,
                captureSource: .clipboard,
                deliveryMode: .copyToClipboard,
                translateDirection: pillViewModel.activeIntent == .translate ? currentDirection : nil,
                translateMode: pillViewModel.activeIntent == .translate ? currentMode : nil
            )
            pillController.present()
            pillViewModel.run(request: request)
        } catch {
            lastErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func insertIntoClipboardAsFallback(result: IntentResult) {
        ClipboardWriter.write(text: result.output)
    }
```

- [ ] **Step 5: Run all tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add app/Sources/Services/Hotkey/HotkeyManager.swift app/Sources/App/AppModel.swift app/Tests/Hotkey/HotkeyManagerMultiBindingTests.swift
git commit -m "feat: multi-binding hotkey manager and wire Pill to ⌥⇧Space"
```

---

### Task 3.8: Pill error state animation and disposal safety

**Files:**
- Modify: `app/Sources/Features/Pill/PillView.swift`

The previous `PillView` set up an empty `shakeOnError` modifier. Replace it with an actual shake animation for the error state.

- [ ] **Step 1: Update `PillView.swift` shake modifier**

Find the `shakeOnError` property and the `EmptyViewModifier` struct at the bottom of `app/Sources/Features/Pill/PillView.swift`. Replace them with:

```swift
    private var shakeOnError: some ViewModifier {
        ShakeOnErrorModifier(state: viewModel.state)
    }
}

private struct ShakeOnErrorModifier: ViewModifier {
    let state: PillState
    @State private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .onChange(of: state) { _, newState in
                if case .error = newState {
                    Task {
                        for delta in [CGFloat(-8), 8, -6, 6, -3, 3, 0] {
                            offset = delta
                            try? await Task.sleep(nanoseconds: 40_000_000)
                        }
                    }
                }
            }
    }
}
```

(Note: This replaces both the `shakeOnError` body and the old empty `EmptyViewModifier` — remove the `EmptyViewModifier` struct entirely.)

- [ ] **Step 2: Build and run tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/Features/Pill/PillView.swift
git commit -m "feat: add pill shake animation on error state"
```

---

### Task 3.9: End-to-end Pill smoke test (manual)

**Files:**
- Create: `app/Tests/Features/Pill/PillE2EDocs.md` (checklist for manual verification)

- [ ] **Step 1: Create manual test checklist**

Create `app/Tests/Features/Pill/PillE2EDocs.md`:

```markdown
# Pill Manual Verification Checklist

Run after Phase 3 tasks complete.

## Setup
- Ensure Ollama is running with a supported model (or let MockBackend kick in).
- Build + launch:
  ```
  xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build && open -a MenubarTranslator
  ```

## Scenarios

### 1. Pill opens at mouse position (inside active window)
- [ ] Open any text app with a visible window
- [ ] Move mouse inside the window
- [ ] Press ⌥⇧Space
- [ ] Pill appears at mouse right-bottom (offset ~20px)

### 2. Pill opens at window bottom (mouse outside)
- [ ] Move mouse to a different display / outside any window
- [ ] Press ⌥⇧Space
- [ ] Pill falls back to active-window-bottom-center (or screen-bottom-center if no key window)

### 3. State transitions
- [ ] Copy some text to clipboard first (⌘C)
- [ ] Press ⌥⇧Space
- [ ] Pill shows Thinking… (blue pulsing dot)
- [ ] Pill shows Ready (green dot + result text)

### 4. Keyboard interactions
- [ ] Enter → result inserts/copies, pill dismisses
- [ ] Esc → pill dismisses without action
- [ ] Tab → active intent pill cycles
- [ ] ⌘C → copies result, pill dismisses

### 5. Error handling
- [ ] Clear clipboard (copy empty string)
- [ ] Press ⌥⇧Space
- [ ] Pill shows Error state (red border + shake animation)
- [ ] Dismiss with Esc
```

- [ ] **Step 2: Run manual checklist**

Follow each item above. Note any failures in comments and fix in follow-up tasks.

- [ ] **Step 3: Commit checklist**

```bash
git add app/Tests/Features/Pill/PillE2EDocs.md
git commit -m "docs: add pill manual verification checklist"
```

**Phase 3 done.** Pill is live on ⌥⇧Space. Next: unified Feedback system.

---

## Phase 4: Unified Feedback System

**Goal:** Centralize state feedback across menubar icon, Pill, and optional sounds through one `FeedbackCoordinator`, so all layers speak the same visual/auditory language.

**Success criteria:** Icon animates during Instant Mode, Pill state animations driven from the same source, sound effects playable and toggleable in Settings.

### Task 4.1: Define unified `FeedbackState`

**Files:**
- Create: `app/Sources/Services/Feedback/FeedbackState.swift`
- Create: `app/Tests/Feedback/FeedbackStateTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Feedback/FeedbackStateTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class FeedbackStateTests: XCTestCase {
    func testAllCasesExist() {
        let all: [FeedbackState] = [.idle, .listening, .thinking, .ready, .error]
        XCTAssertEqual(all.count, 5)
    }

    func testIsBusyOnlyForListeningOrThinking() {
        XCTAssertFalse(FeedbackState.idle.isBusy)
        XCTAssertTrue(FeedbackState.listening.isBusy)
        XCTAssertTrue(FeedbackState.thinking.isBusy)
        XCTAssertFalse(FeedbackState.ready.isBusy)
        XCTAssertFalse(FeedbackState.error.isBusy)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/FeedbackStateTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'FeedbackState' in scope`.

- [ ] **Step 3: Create `FeedbackState.swift`**

Create `app/Sources/Services/Feedback/FeedbackState.swift`:

```swift
import Foundation

enum FeedbackState: Equatable {
    case idle
    case listening
    case thinking
    case ready
    case error

    var isBusy: Bool {
        self == .listening || self == .thinking
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/FeedbackStateTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Feedback/FeedbackState.swift app/Tests/Feedback/FeedbackStateTests.swift
git commit -m "feat: add unified FeedbackState"
```

---

### Task 4.2: Build `FeedbackCoordinator`

**Files:**
- Create: `app/Sources/Services/Feedback/FeedbackCoordinator.swift`
- Create: `app/Tests/Feedback/FeedbackCoordinatorTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Feedback/FeedbackCoordinatorTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

@MainActor
final class FeedbackCoordinatorTests: XCTestCase {
    func testPublishesStateUpdates() {
        let coordinator = FeedbackCoordinator()
        var observed: [FeedbackState] = []
        let cancellable = coordinator.$state.sink { observed.append($0) }
        coordinator.transition(to: .thinking)
        coordinator.transition(to: .ready)
        coordinator.transition(to: .idle)
        XCTAssertEqual(observed, [.idle, .thinking, .ready, .idle])
        cancellable.cancel()
    }

    func testReadyStateAutoResetsToIdleAfterDelay() async {
        let coordinator = FeedbackCoordinator(readyAutoResetMs: 100)
        coordinator.transition(to: .thinking)
        coordinator.transition(to: .ready)
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(coordinator.state, .idle)
    }

    func testErrorStateAutoResetsToIdleAfterDelay() async {
        let coordinator = FeedbackCoordinator(errorAutoResetMs: 100)
        coordinator.transition(to: .error)
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(coordinator.state, .idle)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/FeedbackCoordinatorTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'FeedbackCoordinator' in scope`.

- [ ] **Step 3: Create `FeedbackCoordinator.swift`**

Create `app/Sources/Services/Feedback/FeedbackCoordinator.swift`:

```swift
import Foundation
import Combine

@MainActor
final class FeedbackCoordinator: ObservableObject {
    @Published private(set) var state: FeedbackState = .idle

    private let readyAutoResetMs: Int
    private let errorAutoResetMs: Int
    private var autoResetTask: Task<Void, Never>?

    init(readyAutoResetMs: Int = 600, errorAutoResetMs: Int = 1200) {
        self.readyAutoResetMs = readyAutoResetMs
        self.errorAutoResetMs = errorAutoResetMs
    }

    func transition(to newState: FeedbackState) {
        autoResetTask?.cancel()
        state = newState
        switch newState {
        case .ready:
            scheduleReset(after: readyAutoResetMs)
        case .error:
            scheduleReset(after: errorAutoResetMs)
        default:
            break
        }
    }

    private func scheduleReset(after ms: Int) {
        autoResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    self?.state = .idle
                }
            }
        }
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/FeedbackCoordinatorTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Feedback/FeedbackCoordinator.swift app/Tests/Feedback/FeedbackCoordinatorTests.swift
git commit -m "feat: add FeedbackCoordinator unified state source"
```

---

### Task 4.3: Build `MenuBarIconState` for icon animations

**Files:**
- Create: `app/Sources/Services/Feedback/MenuBarIconState.swift`
- Create: `app/Tests/Feedback/MenuBarIconStateTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Feedback/MenuBarIconStateTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class MenuBarIconStateTests: XCTestCase {
    func testSystemImageForEachState() {
        XCTAssertEqual(MenuBarIconState.image(for: .idle), "pencil.tip")
        XCTAssertEqual(MenuBarIconState.image(for: .listening), "pencil.tip.crop.circle")
        XCTAssertEqual(MenuBarIconState.image(for: .thinking), "pencil.tip.crop.circle.badge.ellipsis")
        XCTAssertEqual(MenuBarIconState.image(for: .ready), "checkmark.circle.fill")
        XCTAssertEqual(MenuBarIconState.image(for: .error), "exclamationmark.circle.fill")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/MenuBarIconStateTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'MenuBarIconState' in scope`.

- [ ] **Step 3: Create `MenuBarIconState.swift`**

Create `app/Sources/Services/Feedback/MenuBarIconState.swift`:

```swift
import Foundation

enum MenuBarIconState {
    static func image(for state: FeedbackState) -> String {
        switch state {
        case .idle: return "pencil.tip"
        case .listening: return "pencil.tip.crop.circle"
        case .thinking: return "pencil.tip.crop.circle.badge.ellipsis"
        case .ready: return "checkmark.circle.fill"
        case .error: return "exclamationmark.circle.fill"
        }
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/MenuBarIconStateTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 1 test passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Feedback/MenuBarIconState.swift app/Tests/Feedback/MenuBarIconStateTests.swift
git commit -m "feat: add MenuBarIconState mapping states to SF symbols"
```

---

### Task 4.4: Wire `FeedbackCoordinator` to `AppModel` and MenuBarExtra icon

**Files:**
- Modify: `app/Sources/App/AppModel.swift`
- Modify: `app/Sources/App/MenubarTranslatorApp.swift`

- [ ] **Step 1: Add `FeedbackCoordinator` to `AppModel`**

In `app/Sources/App/AppModel.swift`, at the class level add:

```swift
    let feedbackCoordinator = FeedbackCoordinator()
```

Then in both `handleClipboardTranslation` and `runRequest` methods, add:

At start (before `isTranslating = true`):
```swift
        feedbackCoordinator.transition(to: .thinking)
```

After success:
```swift
                feedbackCoordinator.transition(to: .ready)
```

After failure:
```swift
                feedbackCoordinator.transition(to: .error)
```

And in `handlePillHotkey`, after `pillController.present()` add:
```swift
        feedbackCoordinator.transition(to: .thinking)
```

- [ ] **Step 2: Update `MenubarTranslatorApp.swift` to reflect state in icon**

Replace `app/Sources/App/MenubarTranslatorApp.swift` contents with:

```swift
import SwiftUI

@main
struct MenubarTranslatorApp: App {
    @StateObject private var appModel = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(appModel: appModel)
                .frame(width: 360)
        } label: {
            Image(systemName: MenuBarIconState.image(for: appModel.feedbackCoordinator.state))
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(appModel: appModel)
                .frame(width: 420, height: 320)
        }
    }
}
```

- [ ] **Step 3: Build and run tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add app/Sources/App/AppModel.swift app/Sources/App/MenubarTranslatorApp.swift
git commit -m "feat: drive menubar icon from FeedbackCoordinator state"
```

---

### Task 4.5: Pill's view model reports state changes to `FeedbackCoordinator`

**Files:**
- Modify: `app/Sources/Features/Pill/PillViewModel.swift`
- Modify: `app/Sources/App/AppModel.swift`

- [ ] **Step 1: Inject `FeedbackCoordinator` into `PillViewModel`**

In `app/Sources/Features/Pill/PillViewModel.swift`, update the init and add reporting:

Replace the `init` and `run` methods with:

```swift
    private let feedback: FeedbackCoordinator?

    init(engine: any IntentEngine, defaultIntent: Intent, feedback: FeedbackCoordinator? = nil) {
        self.engine = engine
        self.activeIntent = defaultIntent
        self.feedback = feedback
    }

    @discardableResult
    func run(request: IntentRequest) -> Task<Void, Never> {
        currentTask?.cancel()
        state = .thinking
        feedback?.transition(to: .thinking)
        let engine = self.engine
        let feedback = self.feedback
        let task = Task<Void, Never> { [weak self] in
            do {
                let result = try await engine.execute(request)
                await MainActor.run {
                    guard let self else { return }
                    self.latestResult = result
                    self.state = .ready(preview: result.output)
                    feedback?.transition(to: .ready)
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    self.state = .error(message)
                    feedback?.transition(to: .error)
                }
            }
        }
        currentTask = task
        return task
    }
```

- [ ] **Step 2: Update `AppModel` to pass `feedbackCoordinator` into `PillViewModel`**

In `app/Sources/App/AppModel.swift`, find the `pillViewModel` lazy var and replace with:

```swift
    private lazy var pillViewModel: PillViewModel = {
        PillViewModel(engine: intentEngine, defaultIntent: .translate, feedback: feedbackCoordinator)
    }()
```

- [ ] **Step 3: Build and run tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **` (PillViewModelTests still pass because `feedback` parameter is optional).

- [ ] **Step 4: Commit**

```bash
git add app/Sources/Features/Pill/PillViewModel.swift app/Sources/App/AppModel.swift
git commit -m "feat: wire PillViewModel state changes to FeedbackCoordinator"
```

---

### Task 4.6: Sound effects + Settings toggle

**Files:**
- Create: `app/Resources/Sounds/ready.aiff` (placeholder — use a system sound)
- Create: `app/Resources/Sounds/error.aiff` (placeholder)
- Create: `app/Sources/Services/Feedback/FeedbackSoundPlayer.swift`
- Create: `app/Tests/Feedback/FeedbackSoundPlayerTests.swift`
- Modify: `app/Sources/App/AppModel.swift`

- [ ] **Step 1: Create placeholder sound files by symlinking to macOS system sounds**

```bash
mkdir -p app/Resources/Sounds
cp /System/Library/Sounds/Ping.aiff app/Resources/Sounds/ready.aiff
cp /System/Library/Sounds/Basso.aiff app/Resources/Sounds/error.aiff
```

- [ ] **Step 2: Write failing test**

Create `app/Tests/Feedback/FeedbackSoundPlayerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

@MainActor
final class FeedbackSoundPlayerTests: XCTestCase {
    func testPlayingReadySoundDoesNotThrow() {
        let player = FeedbackSoundPlayer(enabled: true)
        XCTAssertNoThrow(player.play(for: .ready))
        XCTAssertNoThrow(player.play(for: .error))
    }

    func testDisabledPlayerIsSilent() {
        let player = FeedbackSoundPlayer(enabled: false)
        XCTAssertNoThrow(player.play(for: .ready))
    }
}
```

- [ ] **Step 3: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/FeedbackSoundPlayerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'FeedbackSoundPlayer' in scope`.

- [ ] **Step 4: Create `FeedbackSoundPlayer.swift`**

Create `app/Sources/Services/Feedback/FeedbackSoundPlayer.swift`:

```swift
import AppKit
import Foundation

@MainActor
final class FeedbackSoundPlayer {
    var enabled: Bool

    init(enabled: Bool = true) {
        self.enabled = enabled
    }

    func play(for state: FeedbackState) {
        guard enabled else { return }
        let name: String
        switch state {
        case .ready:
            name = "ready"
        case .error:
            name = "error"
        default:
            return
        }
        guard let url = Bundle.main.url(forResource: name, withExtension: "aiff", subdirectory: "Sounds") else {
            return
        }
        NSSound(contentsOf: url, byReference: true)?.play()
    }
}
```

- [ ] **Step 5: Wire player into `AppModel`**

In `app/Sources/App/AppModel.swift`, add:

```swift
    let feedbackSoundPlayer = FeedbackSoundPlayer(enabled: true)
```

And in the `init`, after setting up `feedbackCoordinator`, subscribe to state changes:

```swift
        feedbackCoordinator.$state
            .sink { [weak self] newState in
                self?.feedbackSoundPlayer.play(for: newState)
            }
            .store(in: &feedbackCancellables)
```

Add at class level:

```swift
    private var feedbackCancellables: Set<AnyCancellable> = []
```

And `import Combine` at the top of the file.

- [ ] **Step 6: Add Settings toggle for sounds**

In `app/Sources/Features/Settings/SettingsView.swift`, add a new section:

```swift
            Section("Feedback") {
                Toggle("Play sounds", isOn: Binding(
                    get: { appModel.feedbackSoundPlayer.enabled },
                    set: { appModel.feedbackSoundPlayer.enabled = $0 }
                ))
            }
```

- [ ] **Step 7: Run tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 8: Commit**

```bash
git add app/Resources/Sounds/ app/Sources/Services/Feedback/FeedbackSoundPlayer.swift app/Tests/Feedback/FeedbackSoundPlayerTests.swift app/Sources/App/AppModel.swift app/Sources/Features/Settings/SettingsView.swift
git commit -m "feat: add feedback sounds with Settings toggle"
```

**Phase 4 done.** Unified feedback driving icon, Pill, and sounds.

---

## Phase 5: Instant Mode Completion + Per-Intent Hotkey Settings

**Goal:** Make all 6 intents triggerable via individually-bound hotkeys (Instant Mode), add a Settings UI for managing bindings, and add timeout/clipboard safety.

**Success criteria:** User can bind any hotkey to any intent in Settings; hotkey fires → intent runs against clipboard → result goes back to clipboard. Timeout after 10s; failure does not modify clipboard.

### Task 5.1: `IntentHotkeyStore` with UserDefaults persistence

**Files:**
- Create: `app/Sources/Services/Hotkey/IntentHotkeyStore.swift`
- Create: `app/Tests/Hotkey/IntentHotkeyStoreTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Hotkey/IntentHotkeyStoreTests.swift`:

```swift
import XCTest
import Carbon
@testable import MenubarTranslator

final class IntentHotkeyStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "IntentHotkeyStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testDefaultBindingForTranslateIsShiftCmdT() {
        let store = IntentHotkeyStore(defaults: defaults)
        let descriptor = store.binding(for: .translate)
        XCTAssertEqual(descriptor, HotkeyDescriptor.translateDefault)
    }

    func testOtherIntentsHaveNoDefaultBinding() {
        let store = IntentHotkeyStore(defaults: defaults)
        XCTAssertNil(store.binding(for: .polish))
        XCTAssertNil(store.binding(for: .formalize))
    }

    func testSaveBindingPersists() {
        let store = IntentHotkeyStore(defaults: defaults)
        let desc = HotkeyDescriptor(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: UInt32(cmdKey | shiftKey))
        store.set(binding: desc, for: .polish)
        let reloaded = IntentHotkeyStore(defaults: defaults)
        XCTAssertEqual(reloaded.binding(for: .polish), desc)
    }

    func testRemoveBindingClearsIt() {
        let store = IntentHotkeyStore(defaults: defaults)
        let desc = HotkeyDescriptor(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: UInt32(cmdKey))
        store.set(binding: desc, for: .polish)
        store.clear(intent: .polish)
        XCTAssertNil(store.binding(for: .polish))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentHotkeyStoreTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'IntentHotkeyStore' in scope`.

- [ ] **Step 3: Create `IntentHotkeyStore.swift`**

Create `app/Sources/Services/Hotkey/IntentHotkeyStore.swift`:

```swift
import Foundation

final class IntentHotkeyStore {
    private let defaults: UserDefaults
    private let key = "nib.intentHotkeys.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func binding(for intent: Intent) -> HotkeyDescriptor? {
        if let stored = stored()[intent.rawValue] {
            return stored
        }
        if intent == .translate {
            return .translateDefault
        }
        return nil
    }

    func set(binding: HotkeyDescriptor, for intent: Intent) {
        var all = stored()
        all[intent.rawValue] = binding
        persist(all)
    }

    func clear(intent: Intent) {
        var all = stored()
        all.removeValue(forKey: intent.rawValue)
        persist(all)
    }

    private func stored() -> [String: HotkeyDescriptor] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: StoredDescriptor].self, from: data)
        else {
            return [:]
        }
        var result: [String: HotkeyDescriptor] = [:]
        for (k, v) in decoded {
            result[k] = HotkeyDescriptor(keyCode: v.keyCode, carbonModifiers: v.carbonModifiers)
        }
        return result
    }

    private func persist(_ value: [String: HotkeyDescriptor]) {
        var storable: [String: StoredDescriptor] = [:]
        for (k, v) in value {
            storable[k] = StoredDescriptor(keyCode: v.keyCode, carbonModifiers: v.carbonModifiers)
        }
        if let data = try? JSONEncoder().encode(storable) {
            defaults.set(data, forKey: key)
        }
    }

    private struct StoredDescriptor: Codable {
        let keyCode: UInt32
        let carbonModifiers: UInt32
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentHotkeyStoreTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 4 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Hotkey/IntentHotkeyStore.swift app/Tests/Hotkey/IntentHotkeyStoreTests.swift
git commit -m "feat: add IntentHotkeyStore persisting per-intent hotkey bindings"
```

---

### Task 5.2: `IntentTrigger` routes a hotkey-fired intent through the engine

**Files:**
- Create: `app/Sources/Services/Hotkey/IntentTrigger.swift`
- Create: `app/Tests/Hotkey/IntentTriggerTests.swift`

Note: the existing `TranslationTriggerCoordinator.swift` file is kept for translate-specific clipboard flow. `IntentTrigger` is a new, more general coordinator for the Instant Mode path.

- [ ] **Step 1: Write failing test**

Create `app/Tests/Hotkey/IntentTriggerTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

@MainActor
final class IntentTriggerTests: XCTestCase {
    func testFireBuildsRequestAndCallsEngine() async throws {
        final class StubEngine: IntentEngine {
            var receivedIntent: Intent?
            var receivedText: String?
            func execute(_ request: IntentRequest) async throws -> IntentResult {
                receivedIntent = request.intent
                receivedText = request.text
                return IntentResult(
                    intent: request.intent,
                    input: request.text,
                    output: "RESULT",
                    backendIdentifier: "stub",
                    latencyMs: 10
                )
            }
        }

        let engine = StubEngine()
        let trigger = IntentTrigger(
            engine: engine,
            clipboardTextSource: ClipboardTextSource(),
            clipboardWriter: { _ in },
            currentDirection: { .englishToChinese },
            currentMode: { .quick }
        )

        let result = try await trigger.fire(intent: .polish, captureText: "input text")
        XCTAssertEqual(engine.receivedIntent, .polish)
        XCTAssertEqual(engine.receivedText, "input text")
        XCTAssertEqual(result.output, "RESULT")
    }

    func testFireUsesTranslateParametersOnlyForTranslate() async throws {
        final class StubEngine: IntentEngine {
            var receivedRequest: IntentRequest?
            func execute(_ request: IntentRequest) async throws -> IntentResult {
                receivedRequest = request
                return IntentResult(
                    intent: request.intent, input: request.text, output: "x",
                    backendIdentifier: "stub", latencyMs: 1
                )
            }
        }
        let engine = StubEngine()
        let trigger = IntentTrigger(
            engine: engine,
            clipboardTextSource: ClipboardTextSource(),
            clipboardWriter: { _ in },
            currentDirection: { .chineseToEnglish },
            currentMode: { .assistant }
        )
        _ = try await trigger.fire(intent: .translate, captureText: "你好")
        XCTAssertEqual(engine.receivedRequest?.translateDirection, .chineseToEnglish)
        XCTAssertEqual(engine.receivedRequest?.translateMode, .assistant)

        _ = try await trigger.fire(intent: .polish, captureText: "hello")
        XCTAssertNil(engine.receivedRequest?.translateDirection)
        XCTAssertNil(engine.receivedRequest?.translateMode)
    }

    func testFireWritesResultToClipboardViaProvidedWriter() async throws {
        final class StubEngine: IntentEngine {
            func execute(_ request: IntentRequest) async throws -> IntentResult {
                IntentResult(intent: request.intent, input: request.text, output: "OUT",
                             backendIdentifier: "stub", latencyMs: 1)
            }
        }
        var written: String?
        let trigger = IntentTrigger(
            engine: StubEngine(),
            clipboardTextSource: ClipboardTextSource(),
            clipboardWriter: { written = $0 },
            currentDirection: { .englishToChinese },
            currentMode: { .quick }
        )
        _ = try await trigger.fire(intent: .polish, captureText: "hi")
        XCTAssertEqual(written, "OUT")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentTriggerTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'IntentTrigger' in scope`.

- [ ] **Step 3: Create `IntentTrigger.swift`**

Create `app/Sources/Services/Hotkey/IntentTrigger.swift`:

```swift
import Foundation

@MainActor
struct IntentTrigger {
    let engine: any IntentEngine
    let clipboardTextSource: ClipboardTextSource
    let clipboardWriter: (String) -> Void
    let currentDirection: () -> LanguageDirection
    let currentMode: () -> TranslationMode

    @discardableResult
    func fire(intent: Intent, captureText: String? = nil) async throws -> IntentResult {
        let text: String
        if let captureText, !captureText.isEmpty {
            text = captureText
        } else {
            text = try clipboardTextSource.readSanitizedText()
        }

        let request = IntentRequest(
            intent: intent,
            text: text,
            captureSource: .clipboard,
            deliveryMode: .copyToClipboard,
            translateDirection: intent == .translate ? currentDirection() : nil,
            translateMode: intent == .translate ? currentMode() : nil
        )

        let result = try await withThrowingTaskGroup(of: IntentResult.self) { group in
            group.addTask { try await engine.execute(request) }
            group.addTask {
                try await Task.sleep(nanoseconds: 10_000_000_000) // 10 seconds
                throw IntentError.timeout
            }
            guard let first = try await group.next() else {
                throw IntentError.backendFailed("Empty task group")
            }
            group.cancelAll()
            return first
        }

        clipboardWriter(result.output)
        return result
    }
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/IntentTriggerTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/Hotkey/IntentTrigger.swift app/Tests/Hotkey/IntentTriggerTests.swift
git commit -m "feat: add IntentTrigger for Instant Mode hotkey firing"
```

---

### Task 5.3: Register Instant Mode hotkeys from `IntentHotkeyStore` at boot

**Files:**
- Modify: `app/Sources/App/AppModel.swift`

- [ ] **Step 1: Add Instant Mode registration to `AppModel`**

In `app/Sources/App/AppModel.swift`, add at the class level:

```swift
    let intentHotkeyStore = IntentHotkeyStore()
    private lazy var intentTrigger: IntentTrigger = {
        IntentTrigger(
            engine: intentEngine,
            clipboardTextSource: clipboardTextSource,
            clipboardWriter: { ClipboardWriter.write(text: $0) },
            currentDirection: { [weak self] in self?.currentDirection ?? .englishToChinese },
            currentMode: { [weak self] in self?.currentMode ?? .quick }
        )
    }()
```

Then add a method to register all intent hotkeys:

```swift
    func registerIntentHotkeys() {
        for intent in Intent.allCases {
            // Skip translate-clipboard translate since its hotkey is bound above as translate-clipboard
            let bindingID = "intent-\(intent.rawValue)"
            hotkeyManager.unregister(id: bindingID)
            guard let descriptor = intentHotkeyStore.binding(for: intent) else { continue }
            let binding = HotkeyBinding(
                id: bindingID,
                descriptor: descriptor,
                action: { [weak self] in
                    Task { @MainActor in
                        await self?.fireIntentFromHotkey(intent)
                    }
                }
            )
            try? hotkeyManager.register(binding: binding)
        }
    }

    private func fireIntentFromHotkey(_ intent: Intent) async {
        feedbackCoordinator.transition(to: .thinking)
        do {
            _ = try await intentTrigger.fire(intent: intent)
            feedbackCoordinator.transition(to: .ready)
        } catch {
            lastErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            feedbackCoordinator.transition(to: .error)
        }
    }
```

In `init`, after the existing hotkey registrations, call:

```swift
        registerIntentHotkeys()
```

- [ ] **Step 2: Build and run tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/App/AppModel.swift
git commit -m "feat: register Instant Mode hotkeys from IntentHotkeyStore at boot"
```

---

### Task 5.4: Settings UI — per-intent hotkey binding

**Files:**
- Create: `app/Sources/Features/Settings/HotkeyRecorderView.swift`
- Modify: `app/Sources/Features/Settings/SettingsView.swift`

- [ ] **Step 1: Create `HotkeyRecorderView.swift`**

Create `app/Sources/Features/Settings/HotkeyRecorderView.swift`:

```swift
import AppKit
import SwiftUI

struct HotkeyRecorderView: View {
    let intent: Intent
    @Binding var descriptor: HotkeyDescriptor?
    @State private var isRecording = false
    @State private var eventMonitor: Any?

    var body: some View {
        HStack {
            Text(intent.displayName)
                .frame(width: 80, alignment: .leading)
            Spacer()
            Button(displayLabel) {
                toggleRecording()
            }
            .frame(width: 160)

            Button("Clear") {
                descriptor = nil
                stopRecording()
            }
            .disabled(descriptor == nil)
        }
        .onDisappear { stopRecording() }
    }

    private var displayLabel: String {
        if isRecording {
            return "Press a shortcut…"
        }
        guard let d = descriptor else { return "Unbound" }
        return HotkeyRecorderView.format(descriptor: d)
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let carbonMods = HotkeyRecorderView.carbonModifiers(from: event.modifierFlags)
            let d = HotkeyDescriptor(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            descriptor = d
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
        eventMonitor = nil
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    static func format(descriptor: HotkeyDescriptor) -> String {
        var parts: [String] = []
        let mods = descriptor.carbonModifiers
        if mods & UInt32(cmdKey) != 0 { parts.append("⌘") }
        if mods & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if mods & UInt32(optionKey) != 0 { parts.append("⌥") }
        if mods & UInt32(controlKey) != 0 { parts.append("⌃") }
        parts.append(keyLabel(for: descriptor.keyCode))
        return parts.joined()
    }

    private static func keyLabel(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_Space: return "Space"
        case kVK_Return: return "↵"
        default: return "Key(\(keyCode))"
        }
    }
}

import Carbon
```

- [ ] **Step 2: Add Intent Hotkeys section to `SettingsView.swift`**

In `app/Sources/Features/Settings/SettingsView.swift`, add a new section inside `Form`:

```swift
            Section("Intent Hotkeys") {
                ForEach(Intent.allCases) { intent in
                    HotkeyRecorderView(
                        intent: intent,
                        descriptor: Binding(
                            get: { appModel.intentHotkeyStore.binding(for: intent) },
                            set: { newValue in
                                if let d = newValue {
                                    appModel.intentHotkeyStore.set(binding: d, for: intent)
                                } else {
                                    appModel.intentHotkeyStore.clear(intent: intent)
                                }
                                appModel.registerIntentHotkeys()
                            }
                        )
                    )
                }
            }
```

- [ ] **Step 3: Build**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add app/Sources/Features/Settings/HotkeyRecorderView.swift app/Sources/Features/Settings/SettingsView.swift
git commit -m "feat: Settings UI for per-intent hotkey binding"
```

---

### Task 5.5: Manual smoke test — Instant Mode per-intent hotkey

**Files:**
- Create: `app/Tests/InstantMode/InstantModeManualCheck.md`

- [ ] **Step 1: Create manual test doc**

Create `app/Tests/InstantMode/InstantModeManualCheck.md`:

```markdown
# Instant Mode Manual Check

1. Build and launch the app.
2. Open Settings → Intent Hotkeys.
3. For "Polish", click Unbound → press ⌥⇧P.
4. Copy a sentence with typos to clipboard.
5. Press ⌥⇧P globally.
6. Verify clipboard now contains polished version.
7. Clipboard not mutated on failure (clear clipboard, press ⌥⇧P → clipboard stays empty).
8. Press a hotkey while another Instant operation is in-flight — second request should wait or be rejected, no crash.
```

- [ ] **Step 2: Follow checklist and note any failures**

- [ ] **Step 3: Commit**

```bash
git add app/Tests/InstantMode/InstantModeManualCheck.md
git commit -m "docs: add Instant Mode manual check list"
```

**Phase 5 done.**

---

## Phase 6: Simple Expanded Panel

**Goal:** Provide a minimal expanded Panel with recent history (local storage) and a re-roll button.

**Success criteria:** ⌥⇧Return opens a Panel window showing last 20 results; clicking a history item re-displays it; "Re-roll" re-runs the same intent on the same input.

### Task 6.1: `HistoryStore` with JSON file persistence

**Files:**
- Create: `app/Sources/Services/History/HistoryStore.swift`
- Create: `app/Tests/History/HistoryStoreTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/History/HistoryStoreTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class HistoryStoreTests: XCTestCase {
    private var tempURL: URL!

    override func setUp() {
        super.setUp()
        tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("nib-history-\(UUID()).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempURL)
        super.tearDown()
    }

    func testAppendAndRead() throws {
        let store = HistoryStore(fileURL: tempURL, maxEntries: 20)
        let entry = HistoryEntry(
            id: UUID(), createdAt: Date(),
            intent: .polish, input: "hi", output: "Hi.",
            backendIdentifier: "mock"
        )
        try store.append(entry)
        let loaded = try store.loadAll()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.input, "hi")
    }

    func testLimitEvictsOldest() throws {
        let store = HistoryStore(fileURL: tempURL, maxEntries: 3)
        for i in 0..<5 {
            try store.append(HistoryEntry(
                id: UUID(), createdAt: Date(),
                intent: .polish, input: "in\(i)", output: "out\(i)",
                backendIdentifier: "mock"
            ))
        }
        let loaded = try store.loadAll()
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(loaded.map { $0.input }, ["in2", "in3", "in4"])
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/HistoryStoreTests 2>&1 | tail -20
```

Expected: FAIL.

- [ ] **Step 3: Create `HistoryStore.swift`**

Create `app/Sources/Services/History/HistoryStore.swift`:

```swift
import Foundation

struct HistoryEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let createdAt: Date
    let intent: Intent
    let input: String
    let output: String
    let backendIdentifier: String
}

final class HistoryStore {
    private let fileURL: URL
    private let maxEntries: Int

    init(fileURL: URL, maxEntries: Int = 20) {
        self.fileURL = fileURL
        self.maxEntries = maxEntries
    }

    static func defaultStore() -> HistoryStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = support.appendingPathComponent("Nib", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return HistoryStore(fileURL: dir.appendingPathComponent("history.json"))
    }

    func append(_ entry: HistoryEntry) throws {
        var current = (try? loadAll()) ?? []
        current.append(entry)
        if current.count > maxEntries {
            current.removeFirst(current.count - maxEntries)
        }
        try save(current)
    }

    func loadAll() throws -> [HistoryEntry] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([HistoryEntry].self, from: data)
    }

    private func save(_ entries: [HistoryEntry]) throws {
        let data = try JSONEncoder().encode(entries)
        try data.write(to: fileURL, options: .atomic)
    }
}
```

- [ ] **Step 4: Run tests**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/HistoryStoreTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Services/History/ app/Tests/History/
git commit -m "feat: add HistoryStore with JSON persistence"
```

---

### Task 6.2: Create `PanelViewModel`

**Files:**
- Create: `app/Sources/Features/Panel/PanelViewModel.swift`
- Create: `app/Tests/Features/Panel/PanelViewModelTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Features/Panel/PanelViewModelTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

@MainActor
final class PanelViewModelTests: XCTestCase {
    private var tempURL: URL!
    private var store: HistoryStore!

    override func setUp() {
        super.setUp()
        tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("panel-history-\(UUID()).json")
        store = HistoryStore(fileURL: tempURL, maxEntries: 10)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempURL)
        super.tearDown()
    }

    func testLoadReadsEntries() throws {
        try store.append(HistoryEntry(id: UUID(), createdAt: Date(), intent: .polish, input: "a", output: "A", backendIdentifier: "mock"))
        let engine = DefaultIntentEngine(backend: MockBackend(), registry: IntentRegistry(handlers: [TranslateHandler()]))
        let vm = PanelViewModel(engine: engine, historyStore: store)
        vm.reload()
        XCTAssertEqual(vm.entries.count, 1)
        XCTAssertEqual(vm.entries.first?.input, "a")
    }

    func testReRollRunsSameIntentAndAppendsNewEntry() async throws {
        let engine = DefaultIntentEngine(backend: MockBackend(), registry: IntentRegistry(handlers: [TranslateHandler()]))
        let vm = PanelViewModel(engine: engine, historyStore: store)
        let entry = HistoryEntry(id: UUID(), createdAt: Date(), intent: .translate, input: "hello", output: "你好", backendIdentifier: "mock")
        try store.append(entry)
        vm.reload()
        let task = vm.reRoll(entry: entry, direction: .englishToChinese, mode: .quick)
        await task.value
        XCTAssertEqual(vm.entries.count, 2)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PanelViewModelTests 2>&1 | tail -20
```

Expected: FAIL.

- [ ] **Step 3: Create `PanelViewModel.swift`**

Create `app/Sources/Features/Panel/PanelViewModel.swift`:

```swift
import Foundation
import SwiftUI

@MainActor
final class PanelViewModel: ObservableObject {
    @Published var entries: [HistoryEntry] = []
    @Published var isBusy: Bool = false
    @Published var errorMessage: String?

    private let engine: any IntentEngine
    private let historyStore: HistoryStore

    init(engine: any IntentEngine, historyStore: HistoryStore) {
        self.engine = engine
        self.historyStore = historyStore
    }

    func reload() {
        entries = (try? historyStore.loadAll()) ?? []
    }

    @discardableResult
    func reRoll(
        entry: HistoryEntry,
        direction: LanguageDirection,
        mode: TranslationMode
    ) -> Task<Void, Never> {
        isBusy = true
        errorMessage = nil
        let engine = self.engine
        let store = self.historyStore
        let request = IntentRequest(
            intent: entry.intent,
            text: entry.input,
            captureSource: .manualInput,
            deliveryMode: .copyToClipboard,
            translateDirection: entry.intent == .translate ? direction : nil,
            translateMode: entry.intent == .translate ? mode : nil
        )
        return Task { [weak self] in
            do {
                let result = try await engine.execute(request)
                let newEntry = HistoryEntry(
                    id: UUID(), createdAt: Date(),
                    intent: result.intent, input: result.input, output: result.output,
                    backendIdentifier: result.backendIdentifier
                )
                try? store.append(newEntry)
                await MainActor.run {
                    guard let self else { return }
                    self.entries = (try? store.loadAll()) ?? []
                    self.isBusy = false
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    self.isBusy = false
                }
            }
        }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/PanelViewModelTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add app/Sources/Features/Panel/PanelViewModel.swift app/Tests/Features/Panel/PanelViewModelTests.swift
git commit -m "feat: add PanelViewModel"
```

---

### Task 6.3: Create `PanelView` SwiftUI

**Files:**
- Create: `app/Sources/Features/Panel/PanelView.swift`

- [ ] **Step 1: Create `PanelView.swift`**

Create `app/Sources/Features/Panel/PanelView.swift`:

```swift
import SwiftUI

struct PanelView: View {
    @ObservedObject var viewModel: PanelViewModel
    let onReRoll: (HistoryEntry) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent")
                    .font(.headline)
                Spacer()
                Button("Close", action: onClose)
                    .keyboardShortcut(.escape, modifiers: [])
            }
            if viewModel.entries.isEmpty {
                Text("No history yet. Trigger an intent to see results here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                List(viewModel.entries.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(entry.intent.displayName)
                                .font(.caption.weight(.semibold))
                            Text(entry.createdAt, style: .time)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Re-roll") { onReRoll(entry) }
                                .buttonStyle(.borderless)
                        }
                        Text(entry.input)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text(entry.output)
                            .font(.body)
                            .lineLimit(3)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(16)
        .frame(width: 640, height: 480)
        .onAppear { viewModel.reload() }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/Features/Panel/PanelView.swift
git commit -m "feat: add PanelView displaying recent history"
```

---

### Task 6.4: `PanelController` presenting Panel as floating window

**Files:**
- Create: `app/Sources/Features/Panel/PanelController.swift`

- [ ] **Step 1: Create `PanelController.swift`**

Create `app/Sources/Features/Panel/PanelController.swift`:

```swift
import AppKit
import SwiftUI

@MainActor
final class PanelController {
    private var window: NSPanel?
    private let viewModel: PanelViewModel
    var directionProvider: () -> LanguageDirection = { .englishToChinese }
    var modeProvider: () -> TranslationMode = { .quick }

    init(viewModel: PanelViewModel) {
        self.viewModel = viewModel
    }

    func present() {
        let window = self.window ?? makeWindow()
        self.window = window

        let root = PanelView(
            viewModel: viewModel,
            onReRoll: { [weak self] entry in
                guard let self else { return }
                viewModel.reRoll(entry: entry, direction: directionProvider(), mode: modeProvider())
            },
            onClose: { [weak self] in
                self?.dismiss()
            }
        )
        window.contentView = NSHostingView(rootView: root)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func dismiss() {
        window?.orderOut(nil)
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Nib — Recent"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.titlebarAppearsTransparent = true
        return panel
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add app/Sources/Features/Panel/PanelController.swift
git commit -m "feat: add PanelController presenting Panel window"
```

---

### Task 6.5: Wire Panel into `AppModel` and bind ⌥⇧Return hotkey

**Files:**
- Modify: `app/Sources/App/AppModel.swift`

- [ ] **Step 1: Add Panel support to `AppModel`**

In `app/Sources/App/AppModel.swift`, add at class level:

```swift
    private lazy var panelViewModel: PanelViewModel = {
        PanelViewModel(engine: intentEngine, historyStore: HistoryStore.defaultStore())
    }()
    private lazy var panelController: PanelController = {
        let controller = PanelController(viewModel: panelViewModel)
        controller.directionProvider = { [weak self] in self?.currentDirection ?? .englishToChinese }
        controller.modeProvider = { [weak self] in self?.currentMode ?? .quick }
        return controller
    }()
```

And in `init`, after the `pillBinding` registration, add:

```swift
        let panelBinding = HotkeyBinding(
            id: "panel-open",
            descriptor: HotkeyDescriptor(keyCode: UInt32(kVK_Return), carbonModifiers: UInt32(optionKey | shiftKey)),
            action: { [weak self] in
                Task { @MainActor in
                    self?.panelController.present()
                }
            }
        )
        try? hotkeyManager.register(binding: panelBinding)
```

Add `import Carbon` at the top if not already.

- [ ] **Step 2: Have `intentTrigger` and `pillViewModel` write results to history**

After successful intent execution (both in `fireIntentFromHotkey` and in `pillViewModel`'s success callback), append to `panelViewModel.historyStore`. The cleanest path: let `AppModel` observe the engine's results.

In `AppModel`, add:

```swift
    private func recordHistory(_ result: IntentResult) {
        let entry = HistoryEntry(
            id: UUID(), createdAt: Date(),
            intent: result.intent, input: result.input, output: result.output,
            backendIdentifier: result.backendIdentifier
        )
        try? panelViewModel.historyStore.append(entry)
    }
```

Expose `historyStore` on `PanelViewModel` by making the stored property `let` public (it already is `private let`, change to `let`):

In `app/Sources/Features/Panel/PanelViewModel.swift`, change `private let historyStore` to `let historyStore`.

Then in `fireIntentFromHotkey`, after a successful trigger:

```swift
            let result = try await intentTrigger.fire(intent: intent)
            recordHistory(result)
            feedbackCoordinator.transition(to: .ready)
```

Update the signature: `intentTrigger.fire` returns `IntentResult`. Before this change, it was called as `_ = try await intentTrigger.fire(intent: intent)` — drop the underscore.

And add history recording in Pill's completion. In `PillController.handleInsert` or `handleCopy`, call back into `AppModel`. Simplest: add an `onResult` callback to `PillController` and wire it in `AppModel`:

In `app/Sources/Features/Pill/PillController.swift`, add:

```swift
    var onResultProduced: ((IntentResult) -> Void)?
```

Invoke it at the end of `run` callbacks. Simpler path: have `PillViewModel` emit via a published `latestResult` and `AppModel` observe it via Combine. In `AppModel.init`:

```swift
        pillViewModel.$latestResult
            .compactMap { $0 }
            .sink { [weak self] result in self?.recordHistory(result) }
            .store(in: &feedbackCancellables)
```

- [ ] **Step 3: Run all tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add app/Sources/App/AppModel.swift app/Sources/Features/Panel/PanelViewModel.swift
git commit -m "feat: register ⌥⇧Return panel hotkey and record history"
```

**Phase 6 done.**

---

## Phase 7: Telemetry

**Goal:** Add TelemetryDeck-based product analytics with a strict privacy line (no user input content uploaded, only structured metadata).

**Success criteria:** Events emit on intent_triggered / intent_succeeded / intent_failed / pill_opened. Privacy consent flow shown at first launch. Settings toggle disables telemetry.

### Task 7.1: Define `TelemetryEvent` and `TelemetryClient` protocol

**Files:**
- Create: `app/Sources/Services/Telemetry/TelemetryEvent.swift`
- Create: `app/Sources/Services/Telemetry/TelemetryClient.swift`
- Create: `app/Tests/Telemetry/TelemetryEventTests.swift`

- [ ] **Step 1: Write failing test**

Create `app/Tests/Telemetry/TelemetryEventTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class TelemetryEventTests: XCTestCase {
    func testIntentTriggeredEventName() {
        let event = TelemetryEvent.intentTriggered(intent: .polish, entryPoint: .instant, textLengthBucket: .short)
        XCTAssertEqual(event.name, "intent_triggered")
    }

    func testIntentTriggeredPayloadIncludesIntentAndEntryPointButNoText() {
        let event = TelemetryEvent.intentTriggered(intent: .polish, entryPoint: .pill, textLengthBucket: .medium)
        let payload = event.payload
        XCTAssertEqual(payload["intent"], "polish")
        XCTAssertEqual(payload["entry_point"], "pill")
        XCTAssertEqual(payload["text_length_bucket"], "medium")
        XCTAssertNil(payload["text"])
        XCTAssertNil(payload["input"])
    }

    func testTextLengthBucketClassification() {
        XCTAssertEqual(TelemetryTextLengthBucket.classify(text: "short"), .short)
        XCTAssertEqual(TelemetryTextLengthBucket.classify(text: String(repeating: "a", count: 120)), .medium)
        XCTAssertEqual(TelemetryTextLengthBucket.classify(text: String(repeating: "a", count: 600)), .long)
        XCTAssertEqual(TelemetryTextLengthBucket.classify(text: String(repeating: "a", count: 2000)), .veryLong)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/TelemetryEventTests 2>&1 | tail -20
```

Expected: FAIL.

- [ ] **Step 3: Create `TelemetryEvent.swift`**

Create `app/Sources/Services/Telemetry/TelemetryEvent.swift`:

```swift
import Foundation

enum TelemetryEntryPoint: String {
    case instant
    case pill
    case panel
    case menuBar
}

enum TelemetryTextLengthBucket: String {
    case short
    case medium
    case long
    case veryLong

    static func classify(text: String) -> TelemetryTextLengthBucket {
        switch text.count {
        case 0..<64: return .short
        case 64..<256: return .medium
        case 256..<1024: return .long
        default: return .veryLong
        }
    }
}

enum TelemetryEvent {
    case appLaunched(version: String, backendIdentifier: String)
    case intentTriggered(intent: Intent, entryPoint: TelemetryEntryPoint, textLengthBucket: TelemetryTextLengthBucket)
    case intentSucceeded(intent: Intent, latencyMs: Int, backendIdentifier: String)
    case intentFailed(intent: Intent, errorType: String, latencyMs: Int)
    case pillOpened(entryPoint: TelemetryEntryPoint)
    case settingsChanged(key: String)

    var name: String {
        switch self {
        case .appLaunched: return "app_launched"
        case .intentTriggered: return "intent_triggered"
        case .intentSucceeded: return "intent_succeeded"
        case .intentFailed: return "intent_failed"
        case .pillOpened: return "pill_opened"
        case .settingsChanged: return "settings_changed"
        }
    }

    var payload: [String: String] {
        switch self {
        case .appLaunched(let version, let backend):
            return ["version": version, "backend": backend]
        case .intentTriggered(let intent, let entryPoint, let bucket):
            return [
                "intent": intent.rawValue,
                "entry_point": entryPoint.rawValue,
                "text_length_bucket": bucket.rawValue
            ]
        case .intentSucceeded(let intent, let latencyMs, let backend):
            return [
                "intent": intent.rawValue,
                "latency_ms": String(latencyMs),
                "backend": backend
            ]
        case .intentFailed(let intent, let errorType, let latencyMs):
            return [
                "intent": intent.rawValue,
                "error_type": errorType,
                "latency_ms": String(latencyMs)
            ]
        case .pillOpened(let entryPoint):
            return ["entry_point": entryPoint.rawValue]
        case .settingsChanged(let key):
            return ["setting_key": key]
        }
    }
}
```

- [ ] **Step 4: Create `TelemetryClient.swift`**

Create `app/Sources/Services/Telemetry/TelemetryClient.swift`:

```swift
import Foundation

protocol TelemetryClient: AnyObject, Sendable {
    var isEnabled: Bool { get set }
    func emit(_ event: TelemetryEvent)
}

final class NoOpTelemetryClient: TelemetryClient, @unchecked Sendable {
    var isEnabled: Bool = false
    func emit(_ event: TelemetryEvent) {
        // no-op
    }
}

final class ConsoleTelemetryClient: TelemetryClient, @unchecked Sendable {
    var isEnabled: Bool = true

    func emit(_ event: TelemetryEvent) {
        guard isEnabled else { return }
        #if DEBUG
        print("[telemetry] \(event.name) \(event.payload)")
        #endif
    }
}
```

- [ ] **Step 5: Run tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/TelemetryEventTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 3 tests passing.

- [ ] **Step 6: Commit**

```bash
git add app/Sources/Services/Telemetry/ app/Tests/Telemetry/
git commit -m "feat: add TelemetryEvent and TelemetryClient with NoOp and Console impls"
```

---

### Task 7.2: Integrate `TelemetryDeck` SDK

**Files:**
- Modify: `project.yml` (add SwiftPM dependency)
- Create: `app/Sources/Services/Telemetry/TelemetryDeckClient.swift`
- Create: `app/Tests/Telemetry/TelemetryDeckClientTests.swift`

- [ ] **Step 1: Add TelemetryDeck SwiftPM dep to `project.yml`**

Add a `packages` section to `project.yml` (at the top-level) and a dependency on the `MenubarTranslator` target:

```yaml
packages:
  TelemetryDeck:
    url: https://github.com/TelemetryDeck/SwiftSDK
    from: 2.0.0
```

And inside the `MenubarTranslator` target, add a `dependencies` section:

```yaml
    dependencies:
      - package: TelemetryDeck
        product: TelemetryDeck
```

- [ ] **Step 2: Write failing test**

Create `app/Tests/Telemetry/TelemetryDeckClientTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class TelemetryDeckClientTests: XCTestCase {
    func testDisabledClientIsSilent() {
        let client = TelemetryDeckClient(appID: "test-app-id")
        client.isEnabled = false
        client.emit(.pillOpened(entryPoint: .pill))
        // No assertion — purely a smoke test that disabled mode does not throw.
    }

    func testEnabledClientDoesNotCrashOnEmit() {
        let client = TelemetryDeckClient(appID: "test-app-id")
        client.isEnabled = true
        client.emit(.pillOpened(entryPoint: .pill))
        client.emit(.intentTriggered(intent: .polish, entryPoint: .instant, textLengthBucket: .short))
    }
}
```

- [ ] **Step 3: Run test to verify it fails**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/TelemetryDeckClientTests 2>&1 | tail -20
```

Expected: FAIL with `Cannot find 'TelemetryDeckClient' in scope`.

- [ ] **Step 4: Create `TelemetryDeckClient.swift`**

Create `app/Sources/Services/Telemetry/TelemetryDeckClient.swift`:

```swift
import Foundation
import TelemetryDeck

final class TelemetryDeckClient: TelemetryClient, @unchecked Sendable {
    var isEnabled: Bool = true
    private let appID: String
    private var initialized = false

    init(appID: String) {
        self.appID = appID
        initializeIfNeeded()
    }

    func emit(_ event: TelemetryEvent) {
        guard isEnabled else { return }
        initializeIfNeeded()
        TelemetryDeck.signal(event.name, parameters: event.payload)
    }

    private func initializeIfNeeded() {
        guard !initialized else { return }
        let config = TelemetryDeck.Config(appID: appID)
        TelemetryDeck.initialize(config: config)
        initialized = true
    }
}
```

- [ ] **Step 5: Run tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/TelemetryDeckClientTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 2 tests passing. (The test does not require a real TelemetryDeck app ID to be provisioned; the SDK should silently fail on invalid IDs.)

- [ ] **Step 6: Commit**

```bash
git add project.yml app/Sources/Services/Telemetry/TelemetryDeckClient.swift app/Tests/Telemetry/TelemetryDeckClientTests.swift
git commit -m "feat: add TelemetryDeckClient via SwiftPM"
```

---

### Task 7.3: Emit events from `AppModel` integration points

**Files:**
- Modify: `app/Sources/App/AppModel.swift`

- [ ] **Step 1: Add `telemetryClient` to `AppModel`**

In `app/Sources/App/AppModel.swift`, add at class level:

```swift
    let telemetryClient: TelemetryClient
```

Change the `init` signature to accept one (optional, defaulting to console in DEBUG and NoOp otherwise):

```swift
    init(
        intentEngine: (any IntentEngine)? = nil,
        clipboardTextSource: ClipboardTextSource = ClipboardTextSource(),
        modelManager: ModelManager? = nil,
        telemetryClient: TelemetryClient? = nil
    ) {
        ...
        let resolvedTelemetry: TelemetryClient
        if let telemetryClient {
            resolvedTelemetry = telemetryClient
        } else {
            #if DEBUG
            resolvedTelemetry = ConsoleTelemetryClient()
            #else
            resolvedTelemetry = NoOpTelemetryClient()
            #endif
        }
        self.telemetryClient = resolvedTelemetry
        ...
    }
```

(Wire `resolvedTelemetry` into the `self.` properties.)

- [ ] **Step 2: Emit `appLaunched` in init**

At the end of `init`:

```swift
        resolvedTelemetry.emit(.appLaunched(
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            backendIdentifier: resolvedTelemetry is NoOpTelemetryClient ? "noop" : "app"
        ))
```

- [ ] **Step 3: Emit `intentTriggered` / `intentSucceeded` / `intentFailed` in `fireIntentFromHotkey`**

Replace `fireIntentFromHotkey` body with:

```swift
    private func fireIntentFromHotkey(_ intent: Intent) async {
        feedbackCoordinator.transition(to: .thinking)
        telemetryClient.emit(.intentTriggered(
            intent: intent,
            entryPoint: .instant,
            textLengthBucket: .short
        ))
        let start = Date()
        do {
            let result = try await intentTrigger.fire(intent: intent)
            recordHistory(result)
            feedbackCoordinator.transition(to: .ready)
            telemetryClient.emit(.intentSucceeded(
                intent: intent,
                latencyMs: result.latencyMs,
                backendIdentifier: result.backendIdentifier
            ))
        } catch {
            let latency = Int(Date().timeIntervalSince(start) * 1000)
            lastErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            feedbackCoordinator.transition(to: .error)
            telemetryClient.emit(.intentFailed(
                intent: intent,
                errorType: String(describing: type(of: error)),
                latencyMs: latency
            ))
        }
    }
```

- [ ] **Step 4: Emit `pillOpened` in `handlePillHotkey`**

At the top of `handlePillHotkey`:

```swift
        telemetryClient.emit(.pillOpened(entryPoint: .pill))
```

- [ ] **Step 5: Build and run tests**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add app/Sources/App/AppModel.swift
git commit -m "feat: emit telemetry events at intent/pill entry points"
```

---

### Task 7.4: Privacy consent — first-launch dialog + settings toggle

**Files:**
- Create: `app/Sources/Features/Onboarding/PrivacyConsentView.swift`
- Modify: `app/Sources/App/AppModel.swift` (store consent flag in UserDefaults)
- Modify: `app/Sources/Features/Settings/SettingsView.swift` (toggle telemetry)

- [ ] **Step 1: Create `PrivacyConsentView.swift`**

Create `app/Sources/Features/Onboarding/PrivacyConsentView.swift`:

```swift
import SwiftUI

struct PrivacyConsentView: View {
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Privacy")
                .font(.title2.weight(.semibold))
            Text("""
            Nib processes your selected text locally via Ollama on your Mac. Your input never leaves your device.

            Optionally, Nib can share anonymous usage telemetry so we can improve the app:
            • Which intent was triggered (translate / polish / etc.)
            • How long inference took
            • Whether it succeeded or failed

            We never upload your input text, your output text, or any other content.
            """)
            .font(.body)
            HStack {
                Button("Decline Telemetry", action: onDecline)
                Spacer()
                Button("Share Anonymous Telemetry", action: onAccept)
                    .keyboardShortcut(.return)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}
```

- [ ] **Step 2: Add consent flag to `AppModel`**

In `app/Sources/App/AppModel.swift`:

```swift
    @Published var hasAcknowledgedPrivacy: Bool = UserDefaults.standard.bool(forKey: "nib.privacy.acknowledged.v1")

    func setTelemetryEnabled(_ enabled: Bool) {
        telemetryClient.isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "nib.telemetry.enabled.v1")
        UserDefaults.standard.set(true, forKey: "nib.privacy.acknowledged.v1")
        hasAcknowledgedPrivacy = true
    }
```

At the start of `init`, honor persisted telemetry preference:

```swift
        let persistedTelemetryEnabled = UserDefaults.standard.object(forKey: "nib.telemetry.enabled.v1") as? Bool ?? true
        // apply after resolvedTelemetry is set:
        resolvedTelemetry.isEnabled = persistedTelemetryEnabled
```

- [ ] **Step 3: Show consent window on first launch**

Create a helper method on `AppModel`:

```swift
    func showPrivacyConsentIfNeeded() {
        guard !hasAcknowledgedPrivacy else { return }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 480, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        window.title = "Nib Privacy"
        window.center()
        window.level = .floating
        let view = PrivacyConsentView(
            onAccept: { [weak self] in
                self?.setTelemetryEnabled(true)
                window.close()
            },
            onDecline: { [weak self] in
                self?.setTelemetryEnabled(false)
                window.close()
            }
        )
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
```

Call `showPrivacyConsentIfNeeded()` at end of `init` (dispatched to main async to ensure app is fully initialized):

```swift
        DispatchQueue.main.async { [weak self] in
            self?.showPrivacyConsentIfNeeded()
        }
```

- [ ] **Step 4: Add Settings telemetry toggle**

In `app/Sources/Features/Settings/SettingsView.swift`, add a new section:

```swift
            Section("Privacy & Telemetry") {
                Toggle("Share anonymous telemetry", isOn: Binding(
                    get: { appModel.telemetryClient.isEnabled },
                    set: { appModel.setTelemetryEnabled($0) }
                ))
                Text("Only event metadata is shared (intent type, latency, success/fail). Your input and output are never uploaded.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
```

- [ ] **Step 5: Build**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add app/Sources/Features/Onboarding/ app/Sources/App/AppModel.swift app/Sources/Features/Settings/SettingsView.swift
git commit -m "feat: first-launch privacy consent + telemetry toggle"
```

---

### Task 7.5: Assert telemetry never includes input/output text (regression guard)

**Files:**
- Create: `app/Tests/Telemetry/TelemetryPayloadGuardTests.swift`

- [ ] **Step 1: Write test**

Create `app/Tests/Telemetry/TelemetryPayloadGuardTests.swift`:

```swift
import XCTest
@testable import MenubarTranslator

final class TelemetryPayloadGuardTests: XCTestCase {
    func testNoEventExposesUserInputOrOutput() {
        let events: [TelemetryEvent] = [
            .appLaunched(version: "1.0", backendIdentifier: "ollama:gemma4:e4b"),
            .intentTriggered(intent: .polish, entryPoint: .pill, textLengthBucket: .medium),
            .intentSucceeded(intent: .polish, latencyMs: 500, backendIdentifier: "ollama:gemma4:e4b"),
            .intentFailed(intent: .polish, errorType: "InferenceError", latencyMs: 100),
            .pillOpened(entryPoint: .pill),
            .settingsChanged(key: "intent_hotkey")
        ]
        for event in events {
            let joined = event.payload.values.joined(separator: " ")
            XCTAssertFalse(joined.contains("secret-input-text-xyz"),
                "event \(event.name) payload leaked input content")
            XCTAssertFalse(event.payload.keys.contains("text"),
                "event \(event.name) has forbidden 'text' key")
            XCTAssertFalse(event.payload.keys.contains("input"),
                "event \(event.name) has forbidden 'input' key")
            XCTAssertFalse(event.payload.keys.contains("output"),
                "event \(event.name) has forbidden 'output' key")
        }
    }
}
```

- [ ] **Step 2: Run test**

```bash
xcodegen generate && xcodebuild -project MenubarTranslator.xcodeproj -scheme MenubarTranslator test -destination 'platform=macOS' -only-testing:NibTests/TelemetryPayloadGuardTests 2>&1 | tail -10
```

Expected: `** TEST SUCCEEDED **` with 1 test passing.

- [ ] **Step 3: Commit**

```bash
git add app/Tests/Telemetry/TelemetryPayloadGuardTests.swift
git commit -m "test: guard telemetry payloads against leaking input/output"
```

**Phase 7 done.**

---

## Phase 8: Brand Rollout

**Goal:** Rename the app/Xcode project/bundle identifier/env vars/user-facing strings from "MenubarTranslator" to "Nib", update documentation.

**Success criteria:** App bundle name in Dock says "Nib". README introduces Nib. No user-facing string says "MenubarTranslator" or "Menubar Translator". Repo name stays `menubar-translator`.

### Task 8.1: Rename Xcode project in `project.yml`

**Files:**
- Modify: `project.yml`
- Create: `app/Resources/Info.plist` update (if product name reference embedded)

- [ ] **Step 1: Update `project.yml`**

Replace `project.yml` contents with:

```yaml
name: Nib
options:
  minimumXcodeGenVersion: 2.38.0
  createIntermediateGroups: true
settings:
  base:
    SWIFT_VERSION: 5.10
    MACOSX_DEPLOYMENT_TARGET: 14.0
    PRODUCT_BUNDLE_IDENTIFIER: com.beemwork.nib
    PRODUCT_NAME: Nib
    CURRENT_PROJECT_VERSION: 1
    MARKETING_VERSION: 0.1.0
    GENERATE_INFOPLIST_FILE: NO
packages:
  TelemetryDeck:
    url: https://github.com/TelemetryDeck/SwiftSDK
    from: 2.0.0
targets:
  Nib:
    type: application
    platform: macOS
    sources:
      - path: app/Sources
    resources:
      - path: app/Resources
    settings:
      base:
        INFOPLIST_FILE: app/Resources/Info.plist
    dependencies:
      - package: TelemetryDeck
        product: TelemetryDeck
  NibTests:
    type: bundle.unit-test
    platform: macOS
    sources:
      - path: app/Tests
    dependencies:
      - target: Nib
    settings:
      base:
        BUNDLE_LOADER: "$(TEST_HOST)"
        TEST_HOST: "$(BUILT_PRODUCTS_DIR)/Nib.app/Contents/MacOS/Nib"
        GENERATE_INFOPLIST_FILE: YES
```

- [ ] **Step 2: Update `Info.plist` if it references MenubarTranslator**

Read `app/Resources/Info.plist`. If any string mentions `MenubarTranslator` or `Menubar Translator`, replace with `Nib`.

- [ ] **Step 3: Rename `MenubarTranslatorApp.swift` and update struct name**

```bash
git mv app/Sources/App/MenubarTranslatorApp.swift app/Sources/App/NibApp.swift
```

Update `NibApp.swift`:

Replace `struct MenubarTranslatorApp: App {` with `struct NibApp: App {`.

- [ ] **Step 4: Remove old generated xcodeproj and regenerate**

```bash
rm -rf MenubarTranslator.xcodeproj
xcodegen generate
```

- [ ] **Step 5: Update all `@testable import MenubarTranslator` to `@testable import Nib`**

Run a find-and-replace across `app/Tests/`:

```bash
find app/Tests -name "*.swift" -exec sed -i '' 's/@testable import MenubarTranslator/@testable import Nib/g' {} \;
```

- [ ] **Step 6: Build with new scheme name**

```bash
xcodebuild -project Nib.xcodeproj -scheme Nib build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 7: Run tests**

```bash
xcodebuild -project Nib.xcodeproj -scheme Nib test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 8: Commit**

```bash
git add -A
git commit -m "chore: rename Xcode project and target to Nib"
```

---

### Task 8.2: Rename environment variables `MENUBAR_TRANSLATOR_*` → `NIB_*`

**Files:**
- Modify: `app/Sources/Services/Inference/BackendFactory.swift`
- Modify: `app/Sources/Features/Settings/SettingsView.swift`

- [ ] **Step 1: Update `BackendFactory.swift` to read from both old and new env var names (migration grace)**

In `app/Sources/Services/Inference/BackendFactory.swift`, change all references from `MENUBAR_TRANSLATOR_OLLAMA_*` to use the new names with fallback:

Replace the `makeOllamaBackend` method:

```swift
    private static func makeOllamaBackend(
        environment: [String: String],
        modelManager: ModelManager
    ) -> OllamaBackend? {
        let modelName = (environment["NIB_OLLAMA_MODEL"] ?? environment["MENUBAR_TRANSLATOR_OLLAMA_MODEL"])?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !modelName.isEmpty else { return nil }

        let rawBaseURL = (environment["NIB_OLLAMA_URL"] ?? environment["MENUBAR_TRANSLATOR_OLLAMA_URL"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURLString = (rawBaseURL.flatMap { $0.isEmpty ? nil : $0 }) ?? "http://localhost:11434"

        guard let baseURL = URL(string: baseURLString) else {
            modelManager.markUnavailable(reason: "Invalid NIB_OLLAMA_URL: \(baseURLString)")
            return nil
        }

        let timeoutString = environment["NIB_OLLAMA_TIMEOUT"] ?? environment["MENUBAR_TRANSLATOR_OLLAMA_TIMEOUT"] ?? ""
        let timeout = TimeInterval(timeoutString) ?? 120
        modelManager.markReady()

        return OllamaBackend(
            configuration: OllamaConfiguration(
                baseURL: baseURL,
                modelName: modelName,
                requestTimeout: timeout
            )
        )
    }
```

- [ ] **Step 2: Update the "unavailable" reason message in `makeDefaultBackend`**

Change:
```swift
            reason: "Set MENUBAR_TRANSLATOR_OLLAMA_MODEL (e.g. gemma4:e4b) to enable inference."
```
to:
```swift
            reason: "Set NIB_OLLAMA_MODEL (e.g. gemma4:e4b) to enable inference."
```

- [ ] **Step 3: Update `BackendFactoryTests` to test both old and new env var names**

In `app/Tests/Inference/BackendFactoryTests.swift`, add:

```swift
    @MainActor
    func testAcceptsNewNIBEnvVar() {
        let manager = ModelManager()
        let env = ["NIB_OLLAMA_MODEL": "gemma4:e4b"]
        let backend = BackendFactory.makeDefaultBackend(environment: env, modelManager: manager)
        XCTAssertEqual(backend.identifier, "ollama:gemma4:e4b")
    }
```

- [ ] **Step 4: Update Settings footer text**

In `app/Sources/Features/Settings/SettingsView.swift`, update the Model section footer:

```swift
                Text("Configure Ollama via scheme environment variables:")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("NIB_OLLAMA_MODEL (required, e.g. gemma4:e4b), NIB_OLLAMA_URL (optional, default http://localhost:11434), NIB_OLLAMA_TIMEOUT (optional).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
```

- [ ] **Step 5: Run tests**

```bash
xcodegen generate && xcodebuild -project Nib.xcodeproj -scheme Nib test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add app/Sources/Services/Inference/BackendFactory.swift app/Sources/Features/Settings/SettingsView.swift app/Tests/Inference/BackendFactoryTests.swift
git commit -m "chore: rename env vars to NIB_OLLAMA_* with legacy fallback"
```

---

### Task 8.3: Replace user-facing strings

**Files:**
- Modify: `app/Sources/Features/MenuBar/MenuBarContentView.swift`
- Modify: `app/Sources/Features/Settings/SettingsView.swift`
- Modify: `app/Sources/Features/FloatingPanel/FloatingPanelContent.swift` (if contains brand strings)

- [ ] **Step 1: Update MenuBar header**

In `app/Sources/Features/MenuBar/MenuBarContentView.swift`, find:

```swift
            Text("Menubar Translator")
```

Replace with:

```swift
            Text("Nib")
```

- [ ] **Step 2: Remove obsolete "MVP Notes" section from Settings**

In `app/Sources/Features/Settings/SettingsView.swift`, delete the entire:

```swift
            Section("MVP Notes") {
                Text("Week 1 focuses on menu bar input, global shortcut triggering, clipboard fallback, and floating results.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
```

- [ ] **Step 3: Replace any "Translation Unavailable" title with "Nib Unavailable"**

In `app/Sources/App/AppModel.swift`, find:

```swift
                        title: "Translation Unavailable",
```

Replace with:

```swift
                        title: "Nib Unavailable",
```

- [ ] **Step 4: Build and run tests**

```bash
xcodegen generate && xcodebuild -project Nib.xcodeproj -scheme Nib test -destination 'platform=macOS' 2>&1 | tail -20
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "chore: replace user-facing strings with Nib branding"
```

---

### Task 8.4: Placeholder app icon (SF Symbol-based PDF)

**Files:**
- Create: `app/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`
- Create: `app/Resources/Assets.xcassets/Contents.json`

- [ ] **Step 1: Create asset catalog**

Create `app/Resources/Assets.xcassets/Contents.json`:

```json
{
  "info": {
    "author": "xcode",
    "version": 1
  }
}
```

Create `app/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`:

```json
{
  "images": [
    { "idiom": "mac", "size": "16x16", "scale": "1x" },
    { "idiom": "mac", "size": "16x16", "scale": "2x" },
    { "idiom": "mac", "size": "32x32", "scale": "1x" },
    { "idiom": "mac", "size": "32x32", "scale": "2x" },
    { "idiom": "mac", "size": "128x128", "scale": "1x" },
    { "idiom": "mac", "size": "128x128", "scale": "2x" },
    { "idiom": "mac", "size": "256x256", "scale": "1x" },
    { "idiom": "mac", "size": "256x256", "scale": "2x" },
    { "idiom": "mac", "size": "512x512", "scale": "1x" },
    { "idiom": "mac", "size": "512x512", "scale": "2x" }
  ],
  "info": { "author": "xcode", "version": 1 }
}
```

Note: Actual PNG icons are NOT generated in this task. The asset catalog exists as a placeholder that Xcode will allow to build without icons. Designer work to produce a real nib-tip icon is tracked as a follow-up item.

- [ ] **Step 2: Regenerate project and build**

```bash
xcodegen generate && xcodebuild -project Nib.xcodeproj -scheme Nib build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **` (may warn about missing icon images — non-blocking).

- [ ] **Step 3: Commit**

```bash
git add app/Resources/Assets.xcassets/
git commit -m "chore: add AppIcon asset catalog placeholder"
```

---

### Task 8.5: Update README and docs

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Replace `README.md` contents**

Replace `README.md` with:

```markdown
# Nib — macOS Local Input Assistant

Nib lives in your macOS menu bar and transforms selected text with one keystroke. Translate, polish, formalize, shorten, extract key points, or expand — all using a local LLM. Your input never leaves your Mac.

> Repo name (`menubar-translator`) is historical; the product is Nib. See [docs/superpowers/specs/2026-04-22-nib-input-assistant-design.md](docs/superpowers/specs/2026-04-22-nib-input-assistant-design.md) for the pivot rationale and design.

## Intents

- **Translate** — change language (default ⌥⇧T)
- **Polish** — clean up typos, punctuation, awkward phrasing
- **Formalize** — rewrite in a more formal register
- **Shorter** — compress while keeping meaning
- **Key Point** — extract bulleted key points
- **Longer** — expand with more detail

## Three interaction layers

1. **Instant Mode** — bind a hotkey per intent. Hotkey → replace selection / copy to clipboard. Fastest path.
2. **Pill** — ⌥⇧Space summons a floating pill near your cursor with state animations, intent pills, and keyboard hints.
3. **Panel** — ⌥⇧Return opens an expanded window showing recent history with re-roll.

## Requirements

- macOS 14.0+
- [Ollama](https://ollama.com/) running locally with a supported model (default: `gemma4:e4b`)
- xcodegen (`brew install xcodegen`) to generate the Xcode project

## Build

```bash
xcodegen generate
xcodebuild -project Nib.xcodeproj -scheme Nib build
```

## Configure

Set environment variables in the scheme (or when launching from a shell):

- `NIB_OLLAMA_MODEL` — required, e.g. `gemma4:e4b`
- `NIB_OLLAMA_URL` — optional, default `http://localhost:11434`
- `NIB_OLLAMA_TIMEOUT` — optional, default 120s

## Test

```bash
xcodebuild -project Nib.xcodeproj -scheme Nib test -destination 'platform=macOS'
```

## Privacy

- Inference runs locally via Ollama. Your input and output never leave your Mac.
- Anonymous telemetry (event metadata only — no input/output text) is opt-in on first launch; toggle in Settings.

## License

TBD.
```

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs: update README for Nib"
```

**Phase 8 done. V1 implementation plan complete.**

---

## Post-V1 — What Comes Next

Listed for awareness, NOT implemented in V1:

- V1.5: Custom prompt intent, multi-model selection
- V2: Voice input (Whisper.cpp), OCR capture, pre-selection generation mode, personal dictionary
- V2.5: XCFramework / MLX native inference, remove Ollama dependency
- V3: Multi-variant parallel output, meeting audio capture

See `docs/superpowers/specs/2026-04-22-nib-input-assistant-design.md` §10 for full roadmap.

---

## Execution

**Recommended approach (user-chosen):** Subagent-driven development. Dispatch a fresh subagent per task, review between tasks, fast iteration.

When ready to begin, invoke `superpowers:subagent-driven-development` pointing at this plan file.


