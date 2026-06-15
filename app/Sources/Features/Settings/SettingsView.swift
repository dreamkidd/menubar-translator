import SwiftUI

struct SettingsView: View {
    @ObservedObject private var appModel: AppModel
    @ObservedObject private var modelManager: ModelManager
    @ObservedObject private var translationModelManager: TranslationModelManager

    init(appModel: AppModel) {
        self._appModel = ObservedObject(wrappedValue: appModel)
        self._modelManager = ObservedObject(wrappedValue: appModel.modelManager)
        self._translationModelManager = ObservedObject(wrappedValue: appModel.translationModelManager)
    }

    var body: some View {
        Form {
            Section("Translation") {
                Picker("Default Direction", selection: $appModel.currentDirection) {
                    ForEach(LanguageDirection.allCases) { direction in
                        Text(direction.displayName).tag(direction)
                    }
                }

                LabeledContent("Default Mode") {
                    Text(appModel.currentMode.displayName)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Quick Mode") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Temperature")
                        Spacer()
                        Text(String(format: "%.2f", appModel.quickTemperature))
                            .foregroundStyle(.secondary)
                    }

                    Slider(value: $appModel.quickTemperature, in: 0...1, step: 0.05)
                }

                Stepper(value: $appModel.quickMaxOutputTokens, in: 64...1024, step: 32) {
                    Text("Max Output Tokens: \(appModel.quickMaxOutputTokens)")
                }

                Text("Quick mode always returns concise translation output. Assistant mode is reserved for a later stage.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Local Translation Model") {
                LabeledContent("Backend", value: "Core ML")
                LabeledContent("Model ID", value: "opus-mul-en-big-coreml")
                LabeledContent("Direction", value: LanguageDirection.chineseToEnglish.displayName)
                LabeledContent("Status", value: translationModelManager.status.description)
                Button {
                    appModel.downloadTranslationModel()
                } label: {
                    translationModelDownloadButtonLabel
                }
                .disabled(
                    !translationModelManager.status.isDownloadActionEnabled ||
                    appModel.isDownloadingTranslationModel
                )
                if translationModelManager.status.isDownloadInProgress || appModel.isDownloadingTranslationModel {
                    translationDownloadProgressView
                }
                Text("Quick translation uses this local Core ML package first. The first download is networked; later translation runs from local files.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Assistant Model") {
                LabeledContent("Backend", value: "MLX")
                LabeledContent(
                    "Model ID",
                    value: MLXConfiguration(environment: ProcessInfo.processInfo.environment).modelID
                )
                LabeledContent("Status", value: modelManager.status.description)
                Button {
                    appModel.downloadModel()
                } label: {
                    modelDownloadButtonLabel
                }
                .disabled(!modelManager.status.isDownloadActionEnabled || appModel.isDownloadingModel)
                if modelManager.status.isDownloadInProgress || appModel.isDownloadingModel {
                    downloadProgressView
                }
                Text("Assistant intents use the configured MLX model and reuse the local cache after download.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("MVP Notes") {
                Text("Week 1 focuses on menu bar input, global shortcut triggering, clipboard fallback, and floating results.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
    }

    @ViewBuilder
    private var modelDownloadButtonLabel: some View {
        if modelManager.status.showsDownloadActivityIndicator || appModel.isDownloadingModel {
            HStack {
                ProgressView()
                    .controlSize(.small)
                Text(modelManager.status.downloadActionTitle)
            }
        } else if !modelManager.status.isDownloadActionEnabled {
            HStack {
                Image(systemName: "checkmark.circle")
                Text(modelManager.status.downloadActionTitle)
            }
        } else {
            Text(modelManager.status.downloadActionTitle)
        }
    }

    @ViewBuilder
    private var translationModelDownloadButtonLabel: some View {
        if translationModelManager.status.showsDownloadActivityIndicator || appModel.isDownloadingTranslationModel {
            HStack {
                ProgressView()
                    .controlSize(.small)
                Text(translationModelManager.status.downloadActionTitle)
            }
        } else if !translationModelManager.status.isDownloadActionEnabled {
            HStack {
                Image(systemName: "checkmark.circle")
                Text(translationModelManager.status.downloadActionTitle)
            }
        } else {
            Text(translationModelManager.status.downloadActionTitle)
        }
    }

    @ViewBuilder
    private var downloadProgressView: some View {
        if let progress = modelManager.downloadProgress {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: progress)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView()
        }
    }

    @ViewBuilder
    private var translationDownloadProgressView: some View {
        if let progress = translationModelManager.downloadProgress {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: progress)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView()
        }
    }
}
