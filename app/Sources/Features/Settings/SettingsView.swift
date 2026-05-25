import SwiftUI

struct SettingsView: View {
    @ObservedObject private var appModel: AppModel
    @ObservedObject private var modelManager: ModelManager

    init(appModel: AppModel) {
        self._appModel = ObservedObject(wrappedValue: appModel)
        self._modelManager = ObservedObject(wrappedValue: appModel.modelManager)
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

            Section("Model") {
                LabeledContent("Backend", value: "MLX")
                LabeledContent(
                    "Model ID",
                    value: MLXConfiguration(environment: ProcessInfo.processInfo.environment).modelID
                )
                LabeledContent("Status", value: modelManager.status.description)
                Button {
                    appModel.downloadModel()
                } label: {
                    if appModel.isDownloadingModel {
                        HStack {
                            ProgressView()
                                .controlSize(.small)
                            Text("Downloading Model")
                        }
                    } else {
                        Text("Download Model")
                    }
                }
                .disabled(appModel.isDownloadingModel)
                if appModel.isDownloadingModel {
                    downloadProgressView
                }
                Text("Nib downloads the configured MLX model from Hugging Face on first use and reuses the local cache for later requests.")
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
}
