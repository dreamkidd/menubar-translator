import Foundation

import MLXLMHFAPI

struct MLXConfiguration: Sendable, Equatable {
    static let defaultModelID = "mlx-community/gemma-4-e2b-it-4bit"
    static let defaultRequestTimeout: TimeInterval = 120

    let modelID: String
    let requestTimeout: TimeInterval
    let huggingFaceToken: String?

    var hubClient: HubClient {
        if let huggingFaceToken {
            return HubClient(
                host: HubClient.defaultHost,
                bearerToken: huggingFaceToken
            )
        }
        return .default
    }

    init(environment: [String: String]) {
        let rawModelID = environment["NIB_MLX_MODEL_ID"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawToken = environment["HF_TOKEN"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTimeout = environment["NIB_MLX_REQUEST_TIMEOUT"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        self.modelID = (rawModelID?.isEmpty == false) ? rawModelID! : Self.defaultModelID
        self.requestTimeout = TimeInterval(rawTimeout ?? "") ?? Self.defaultRequestTimeout
        self.huggingFaceToken = (rawToken?.isEmpty == false) ? rawToken : nil
    }
}
