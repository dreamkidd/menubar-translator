# Nib

A native macOS local input assistant focused on low-friction text refinement and translation workflows.

## Product Direction

The current version is optimized for three interaction modes:

- **B. Menu bar resident app**
- **C. Global shortcut + floating result panel**
- **D. Clipboard-assisted fallback**

In one sentence:

> Select text, trigger locally, refine or translate in place.

## Why this shape

This is not intended to be a heavy window-based writing app.
It is meant to feel like a lightweight macOS capability:

- always available
- low interruption
- fast access from any app
- local-first inference

## V1 Scope

### Core flows

1. Manual input from the menu bar popover
2. Global shortcut triggering
3. Clipboard-assisted fallback
4. Floating result and Pill-style feedback

### Not in V1

- voice-first workflow
- OCR
- terminology management
- conversation mode
- automatic clipboard translation
- complex history system

## Bootstrap

This repository currently uses a lightweight native macOS skeleton plus an `XcodeGen` spec.

### Generate the Xcode project on macOS

```bash
brew install xcodegen
xcodegen generate
open Nib.xcodeproj
```

### Current status

- native macOS skeleton initialized
- menu bar / floating panel / translation abstractions scaffolded
- week-1 MVP issues created in GitHub
- native MLX inference is the active backend direction

## Local MLX Inference

Nib is migrating to native MLX inference on Apple Silicon.

Optional environment variables:

- `NIB_MLX_MODEL_ID` - override the default `mlx-community/gemma-4-e2b-it-4bit`
- `NIB_MLX_REQUEST_TIMEOUT` - request timeout in seconds
- `HF_TOKEN` - optional Hugging Face token for gated models

First use downloads the selected model from Hugging Face and reuses the local cache for later requests.

## Docs

- [Product](docs/product.md)
- [Tech](docs/tech.md)
- [Roadmap](docs/roadmap.md)
- [Local Translation](docs/local-translation.md)

## Initial Milestone

**MVP - macOS Native Local Translator**

Goal for the first week:

- menu bar app works
- global shortcut works
- clipboard text can be translated
- floating panel can show results
- local inference path has a working spike
