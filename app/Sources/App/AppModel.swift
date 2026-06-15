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
    @Published private(set) var isDownloadingModel: Bool = false
    @Published private(set) var isDownloadingTranslationModel: Bool = false

    let intentEngine: any IntentEngine
    let clipboardTextSource: ClipboardTextSource
    let modelManager: ModelManager
    let translationModelManager: TranslationModelManager
    private let modelDownloader: any ModelDownloading
    private let translationModelDownloader: any TranslationModelDownloading
    private let triggerCoordinator: TranslationTriggerCoordinator
    private let hotkeyManager: HotkeyManager
    private let floatingPanelController = FloatingPanelController()

    init(
        intentEngine: (any IntentEngine)? = nil,
        clipboardTextSource: ClipboardTextSource = ClipboardTextSource(),
        modelManager: ModelManager? = nil,
        modelDownloader: (any ModelDownloading)? = nil,
        translationModelManager: TranslationModelManager? = nil,
        translationModelDownloader: (any TranslationModelDownloading)? = nil
    ) {
        let hotkeyManager = HotkeyManager()
        let resolvedModelManager = modelManager ?? ModelManager()
        let resolvedTranslationModelManager = translationModelManager ?? TranslationModelManager()
        let sharedModelLoader = MLXModelLoader()
        let resolvedIntentEngine: any IntentEngine
        if let intentEngine {
            resolvedIntentEngine = intentEngine
        } else {
            let backend = BackendFactory.makeDefaultBackend(
                modelManager: resolvedModelManager,
                loader: sharedModelLoader
            )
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
        self.translationModelManager = resolvedTranslationModelManager
        let resolvedModelDownloader = modelDownloader ?? BackendFactory.makeDefaultModelDownloader(
            modelManager: resolvedModelManager,
            loader: sharedModelLoader
        )
        self.modelDownloader = resolvedModelDownloader
        let resolvedTranslationModelDownloader = translationModelDownloader ?? CoreMLTranslationModelDownloader(
            manager: resolvedTranslationModelManager
        )
        self.translationModelDownloader = resolvedTranslationModelDownloader
        let localTranslationBackend = CoreMLMTBackend(specs: CoreMLMTBackend.defaultSpecs())
        let translationOrchestrator = TranslationOrchestrator(
            primaryBackend: localTranslationBackend,
            fallbackBackend: AppleTranslationBackend.makeSystemIfAvailable()
        )
        self.triggerCoordinator = TranslationTriggerCoordinator(
            clipboardTextSource: clipboardTextSource,
            intentEngine: resolvedIntentEngine,
            translationOrchestrator: translationOrchestrator
        )
        self.hotkeyManager = hotkeyManager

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

        Task {
            await resolvedModelDownloader.refreshAvailability()
        }
        Task {
            await resolvedTranslationModelDownloader.refreshAvailability()
        }
    }

    // MARK: - Pill

    private lazy var pillViewModel: PillViewModel = {
        PillViewModel(
            engine: intentEngine,
            defaultIntent: .translate,
            modelManager: modelManager
        )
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
        pillController.present()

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
            pillViewModel.run(request: request)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            lastErrorMessage = message
            pillViewModel.showError(message)
        }
    }

    private func insertIntoClipboardAsFallback(result: IntentResult) {
        ClipboardWriter.write(text: result.output)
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
        handleClipboardTranslation(
            showFloatingPanelOnSuccess: true,
            showFloatingPanelOnFailure: false,
            preferSelection: false
        )
    }

    func copyLatestTranslation() {
        guard let translatedText = latestResult?.output else { return }
        ClipboardWriter.write(text: translatedText)
    }

    @discardableResult
    func downloadModel() -> Task<Void, Never> {
        guard !isDownloadingModel else {
            ModelDownloadDiagnostics.info(
                "model_download ui_request_ignored reason=already_downloading"
            )
            return Task {}
        }

        ModelDownloadDiagnostics.info("model_download ui_request_started")
        isDownloadingModel = true
        lastErrorMessage = nil

        let downloader = modelDownloader
        return Task {
            defer {
                ModelDownloadDiagnostics.info("model_download ui_request_finished")
                isDownloadingModel = false
            }

            do {
                try await downloader.downloadModel()
            } catch {
                lastErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                ModelDownloadDiagnostics.error(
                    "model_download ui_request_failed error=\(lastErrorMessage ?? error.localizedDescription)"
                )
            }
        }
    }

    @discardableResult
    func downloadTranslationModel() -> Task<Void, Never> {
        guard !isDownloadingTranslationModel else {
            return Task {}
        }

        isDownloadingTranslationModel = true
        lastErrorMessage = nil

        let downloader = translationModelDownloader
        return Task {
            defer {
                isDownloadingTranslationModel = false
            }

            do {
                try await downloader.downloadModel()
            } catch {
                lastErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func handleGlobalShortcutTrigger() {
        handleClipboardTranslation(
            showFloatingPanelOnSuccess: true,
            showFloatingPanelOnFailure: true,
            preferSelection: true
        )
    }

    private func handleClipboardTranslation(
        showFloatingPanelOnSuccess: Bool,
        showFloatingPanelOnFailure: Bool,
        preferSelection: Bool
    ) {
        isTranslating = true
        lastErrorMessage = nil

        Task {
            defer { isTranslating = false }

            do {
                let result: IntentResult
                if preferSelection {
                    result = try await triggerCoordinator.translateFromPreferredSource(
                        direction: currentDirection,
                        mode: currentMode
                    )
                } else {
                    result = try await triggerCoordinator.translateFromClipboard(
                        direction: currentDirection,
                        mode: currentMode
                    )
                }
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
                        body: "No usable selected or copied text was found, or the local translation model is unavailable.\n\nDetails: \(message)"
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
