# Local Translation

Nib's quick translation path is designed for local machine translation first.

## Runtime Shape

Global shortcut translation uses this path:

```text
AccessibilitySelectedTextSource
  -> ClipboardTextSource fallback
  -> TranslationOrchestrator
  -> CoreMLMTBackend
  -> AppleTranslationBackend fallback when available
  -> FloatingPanel
```

The MLX LLM backend remains available for assistant-style intents, but it is not the default quick translation backend.
`CoreMLMTBackend` is the primary local MT path. `AppleTranslationBackend` is registered only on macOS 26+ and only as a local fallback when the Core ML model package is missing, unsupported, or not ready.

## Model Package Layout

The first Core ML MT backend expects local model packages under:

```text
~/Library/Application Support/Nib/TranslationModels/
├── opus-en-zh/
│   ├── encoder.mlpackage
│   ├── decoder.mlpackage
│   └── tokenizer/
└── opus-mul-en/
    ├── OpusMT_Encoder_128.mlpackage
    ├── OpusMT_Decoder_128.mlpackage
    └── tokenizer/
```

The default model slots are:

- `opus-en-zh-coreml`: English to Chinese, custom slot for a compatible Core ML encoder/decoder package.
- `opus-mul-en-big-coreml`: Chinese to English via a multilingual-to-English Core ML package layout.

The app does not require Python at runtime. It only loads local model packages and tokenizer assets. If the model package is missing, quick translation can use Apple's on-device Translation framework on supported systems with installed language packages. It does not fall back to the LLM backend.

To install the Chinese-to-English Core ML package from the app, open Settings and use the Local Translation Model download button. The app downloader is native Swift and writes the package to the same default model directory.

The same package can also be installed from the command line without Python:

```bash
scripts/install-opus-mul-en-coreml.sh
```

The script downloads the public `aoiandroid/opus-mt-mul-en-big-coreml` package into the default model directory. This is a first-time model acquisition step; translation itself stays local after the package is present. The repository is roughly 1.2GB. Set `NIB_TRANSLATION_MODEL_DIR` to install into a different `opus-mul-en` directory.

## Apple Translation Fallback

Apple's Translation framework is treated as an OS-provided local backend, not as the core strategy. It is useful for an immediately working on-device path while the dedicated Core ML MT runner matures, but it has two constraints:

- It is registered only when the system exposes the direct `TranslationSession(installedSource:target:)` API.
- It requires the relevant Apple language package to be installed locally; missing packages are surfaced as local model availability errors.
- System availability and translation calls are wrapped in a short local timeout so a stuck OS translation service cannot hang the global shortcut path.

## Current Boundary

The first implementation establishes Swift-native routing, selection-first capture, the Core ML MT backend, and the OS local fallback. `CoreMLMTModelRunner` now performs a greedy encoder/decoder loop for model packages with these Core ML signatures:

- Encoder inputs: `input_ids`, `attention_mask`; output: `output`
- Decoder inputs: `input_ids`, `encoder_hidden_states`, `encoder_attention_mask`; output: `logits`

Chinese to English has a concrete default package layout. English to Chinese remains a model asset slot until a compatible Core ML package is supplied or converted. The routing, text capture, and presentation layers do not need to change when that asset is added.

## Live Smoke

The regular test suite does not require large model assets. To run the real Core ML MT smoke test after installing the package:

```bash
NIB_RUN_REAL_COREML_MT_SMOKE=1 xcodebuild -project Nib.xcodeproj -scheme NibTests -destination 'platform=macOS' -only-testing:NibTests/CoreMLMTLiveSmokeTests test
```

Set `NIB_COREML_MT_MODEL_ROOT` if the package was installed outside the default `TranslationModels` root.
If Xcode does not propagate those environment variables into the test host, write the model root into the smoke marker and rerun the same test:

```bash
printf '/private/tmp/nib-coreml-mt-smoke\n' > /private/tmp/nib-run-real-coreml-mt-smoke
xcodebuild -project Nib.xcodeproj -scheme NibTests -destination 'platform=macOS' -only-testing:NibTests/CoreMLMTLiveSmokeTests test
```
