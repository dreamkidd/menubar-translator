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
            let library: IntentPromptLibrary
            do {
                library = try IntentPromptLibrary.loadBundled()
            } catch {
                assertionFailure("Failed to load IntentPrompts.json: \(error)")
                library = IntentPromptLibrary(templates: [:])
            }
            var handlers: [any IntentHandler] = [TranslateHandler()]
            if let h = try? PolishHandler(library: library) { handlers.append(h) }
            if let h = try? FormalizeHandler(library: library) { handlers.append(h) }
            if let h = try? ShorterHandler(library: library) { handlers.append(h) }
            if let h = try? KeyPointHandler(library: library) { handlers.append(h) }
            if let h = try? LongHandler(library: library) { handlers.append(h) }
            let registry = IntentRegistry(handlers: handlers)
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
