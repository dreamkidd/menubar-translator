# Pill Manual Verification Checklist

Run after Phase 3 tasks complete.

## Setup
- Optionally set `NIB_MLX_MODEL_ID` if you want to override the default `mlx-community/gemma-4-e2b-it-4bit`.
- First use may take time because Nib downloads the MLX model from Hugging Face and reuses the local cache afterward.
- Build + launch:
  ```
  xcodegen generate && xcodebuild -project Nib.xcodeproj -scheme Nib build && open -a Nib
  ```

## Scenarios

### 1. Pill opens at mouse position (inside active window)
- [ ] Open any text app with a visible window
- [ ] Move mouse inside the window
- [ ] Press Option-Shift-Space
- [ ] Pill appears at mouse right-bottom (offset about 20px)

### 2. Pill opens at window bottom (mouse outside)
- [ ] Move mouse to a different display / outside any window
- [ ] Press Option-Shift-Space
- [ ] Pill falls back to active-window-bottom-center (or screen-bottom-center if no key window)

### 3. State transitions
- [ ] Copy some text to clipboard first (Command-C)
- [ ] Press Option-Shift-Space
- [ ] Pill shows Thinking... (blue pulsing dot)
- [ ] Pill shows Ready (green dot + result text)

### 4. Keyboard interactions
- [ ] Enter -> result inserts/copies, pill dismisses
- [ ] Esc -> pill dismisses without action
- [ ] Tab -> active intent pill cycles
- [ ] Command-C -> copies result, pill dismisses

### 5. Error handling
- [ ] Clear clipboard (copy empty string)
- [ ] Press Option-Shift-Space
- [ ] Pill shows Error state (red border + shake animation)
- [ ] Dismiss with Esc
