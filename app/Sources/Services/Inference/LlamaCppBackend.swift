import Foundation

@_silgen_name("menubar_llama_generate")
private func menubarLlamaGenerate(
    _ dylibPath: UnsafePointer<CChar>,
    _ modelPath: UnsafePointer<CChar>,
    _ contextSize: Int32,
    _ threadCount: Int32,
    _ prompt: UnsafePointer<CChar>,
    _ temperature: Float,
    _ maxOutputTokens: Int32,
    _ errorOut: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
) -> UnsafeMutablePointer<CChar>?

@_silgen_name("menubar_llama_string_free")
private func menubarLlamaStringFree(_ pointer: UnsafeMutablePointer<CChar>?)

struct LlamaCppConfiguration: Sendable {
    let modelPath: String
    let contextSize: Int
    let threadCount: Int

    init(
        modelPath: String,
        contextSize: Int = 2048,
        threadCount: Int = ProcessInfo.processInfo.processorCount
    ) {
        self.modelPath = modelPath
        self.contextSize = contextSize
        self.threadCount = threadCount
    }
}

struct LlamaCppRuntimeStatus: Sendable {
    let sourceDirectoryPath: String?
    let dylibPath: String?
}

enum LlamaCppRuntimeLocator {
    static func detect(environment: [String: String]) -> LlamaCppRuntimeStatus {
        let fileManager = FileManager.default
        let cwd = fileManager.currentDirectoryPath

        let sourceCandidates = [
            environment["MENUBAR_TRANSLATOR_LLAMA_CPP_SOURCE_PATH"],
            "\(cwd)/third_party/llama.cpp",
            "\(cwd)/../third_party/llama.cpp"
        ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }

        let sourceDirectoryPath = sourceCandidates.first(where: { !$0.isEmpty && fileManager.fileExists(atPath: $0) })

        let dylibCandidates = [
            environment["MENUBAR_TRANSLATOR_LLAMA_CPP_LIB_PATH"],
            sourceDirectoryPath.map { "\($0)/build/src/libllama.dylib" },
            sourceDirectoryPath.map { "\($0)/build/bin/libllama.dylib" }
        ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }

        let dylibPath = dylibCandidates.first(where: { !$0.isEmpty && fileManager.fileExists(atPath: $0) })

        return LlamaCppRuntimeStatus(
            sourceDirectoryPath: sourceDirectoryPath,
            dylibPath: dylibPath
        )
    }
}

protocol LlamaCppBridge: Sendable {
    var isAvailable: Bool { get }
    var unavailableReason: String? { get }

    func generate(
        prompt: String,
        configuration: LlamaCppConfiguration,
        options: TranslationOptions
    ) async throws -> String
}

private struct FailedLlamaCppBridge: LlamaCppBridge {
    let unavailableReason: String?

    var isAvailable: Bool { false }

    func generate(
        prompt: String,
        configuration: LlamaCppConfiguration,
        options: TranslationOptions
    ) async throws -> String {
        throw TranslationError.engineUnavailable
    }
}

private struct DynamicLlamaCppBridge: LlamaCppBridge {
    let runtimeStatus: LlamaCppRuntimeStatus

    var isAvailable: Bool { true }
    var unavailableReason: String? { nil }

    func generate(
        prompt: String,
        configuration: LlamaCppConfiguration,
        options: TranslationOptions
    ) async throws -> String {
        guard let dylibPath = runtimeStatus.dylibPath else {
            throw TranslationError.engineUnavailable
        }

        return try await Task.detached(priority: .userInitiated) {
            var errorPointer: UnsafeMutablePointer<CChar>?

            let outputPointer = dylibPath.withCString { dylibCString in
                configuration.modelPath.withCString { modelCString in
                    prompt.withCString { promptCString in
                        menubarLlamaGenerate(
                            dylibCString,
                            modelCString,
                            Int32(configuration.contextSize),
                            Int32(configuration.threadCount),
                            promptCString,
                            Float(options.temperature),
                            Int32(options.maxOutputTokens),
                            &errorPointer
                        )
                    }
                }
            }

            defer {
                menubarLlamaStringFree(outputPointer)
                menubarLlamaStringFree(errorPointer)
            }

            if let errorPointer {
                throw TranslationError.translationFailed(String(cString: errorPointer))
            }

            guard let outputPointer else {
                throw TranslationError.invalidModelOutput
            }

            return String(cString: outputPointer)
        }.value
    }
}

struct UnlinkedLlamaCppBridge: LlamaCppBridge {
    let unavailableReason: String?

    var isAvailable: Bool { false }

    func generate(
        prompt: String,
        configuration: LlamaCppConfiguration,
        options: TranslationOptions
    ) async throws -> String {
        throw TranslationError.engineUnavailable
    }
}

struct LlamaCppBridgeProvider {
    static func makeDefaultBridge(status: LlamaCppRuntimeStatus) -> LlamaCppBridge {
        guard let sourcePath = status.sourceDirectoryPath else {
            return UnlinkedLlamaCppBridge(
                unavailableReason: "llama.cpp sources not found. Expected third_party/llama.cpp or set MENUBAR_TRANSLATOR_LLAMA_CPP_SOURCE_PATH."
            )
        }

        guard status.dylibPath != nil else {
            return UnlinkedLlamaCppBridge(
                unavailableReason: "Sources found at \(sourcePath), but libllama.dylib is missing. Run ./scripts/build_llama_cpp.sh or set MENUBAR_TRANSLATOR_LLAMA_CPP_LIB_PATH."
            )
        }

        return DynamicLlamaCppBridge(runtimeStatus: status)
    }
}

struct LlamaCppBackend {
    let configuration: LlamaCppConfiguration
    let bridge: LlamaCppBridge

    func generate(prompt: String, options: TranslationOptions) async throws -> String {
        try await bridge.generate(
            prompt: prompt,
            configuration: configuration,
            options: options
        )
    }
}
