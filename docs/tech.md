# Tech

## Current technical direction

### App stack
- **Native macOS app**
- **SwiftUI** for primary UI
- **AppKit bridge** where native macOS capability is needed

### Why native first
The product depends heavily on macOS-native interaction patterns:
- menu bar presence
- global shortcut handling
- floating panels
- accessibility-based selected text access
- low-friction system integration

A cross-platform shell is intentionally not the first choice for V1.

## Core modules

### 1. App Shell
Responsible for:
- app lifecycle
- menu bar app bootstrap
- settings window routing

### 2. Menu Bar Feature
Responsible for:
- status item
- popover
- manual input flow
- lightweight result display

### 3. Trigger Layer
Responsible for:
- global shortcut registration
- deciding translation source
- coordinating selection / clipboard / manual fallback

### 4. Text Source Layer
Responsible for:
- selected text retrieval
- clipboard reading
- input sanitization

### 5. Quick Translation Layer
Responsible for:
- `LocalTranslationRequest`
- `LocalTranslationResult`
- local machine translation backend routing
- Core ML model package loading
- Apple Translation fallback when available

### 6. Presentation Layer
Responsible for:
- floating result panel
- copy / close actions
- non-intrusive display

### 7. Assistant Inference Layer
Responsible for:
- MLX LLM inference for assistant-style intents
- model presence / readiness checks
- Hugging Face download and cache state

## Suggested directory layout

```text
menubar-translator/
├── README.md
├── docs/
│   ├── product.md
│   ├── tech.md
│   └── roadmap.md
└── app/
    ├── Features/
    │   ├── MenuBar/
    │   └── FloatingPanel/
    └── Services/
        ├── Translation/
        ├── Hotkey/
        ├── TextSource/
        └── Model/
```

## Runtime translation paths

Nib now has two local runtime paths:

- **Quick translation:** selected text or clipboard text -> `TranslationOrchestrator` -> `CoreMLMTBackend` -> optional Apple Translation fallback -> floating panel.
- **Assistant intents:** menu bar or Pill intent request -> `IntentEngine` -> intent handler -> MLX backend.

Quick translation intentionally does not fall back to the LLM backend. If the Core ML machine translation package is unavailable, the app either uses Apple's on-device Translation framework when the OS exposes a usable local API, or surfaces a model availability error.

The quick translation backend interface is:

```swift
protocol LocalTranslationBackend: Sendable {
    var identifier: String { get }
    func translate(_ request: LocalTranslationRequest) async throws -> LocalTranslationOutput
}
```

The assistant inference backend remains abstracted behind:

```swift
protocol InferenceBackend: Sendable {
    var identifier: String { get }
    func infer(_ prompt: InferencePrompt) async throws -> InferenceRawResult
}
```

## Current validation boundary

The regular unit test suite covers:

- selected-text and clipboard fallback capture
- quick translation orchestration
- Core ML model package layout checks
- tokenizer loading for Marian-style assets
- model download state and partial download behavior
- MLX backend routing and model manager state
- floating panel and Pill state behavior

The live smoke tests are opt-in because they require large local assets:

- `NIB_RUN_REAL_COREML_MT_SMOKE=1` for the real Core ML machine translation package.
- `NIB_RUN_REAL_MLX_SMOKE=1` for the real MLX LLM backend.
