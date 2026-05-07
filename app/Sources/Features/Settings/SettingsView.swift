import SwiftUI

struct SettingsView: View {
    @ObservedObject var appModel: AppModel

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
                LabeledContent("Status", value: appModel.modelManager.status.description)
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
}
