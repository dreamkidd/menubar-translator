import Foundation

import HFAPI
import MLXLMHFAPI

struct MLXConfiguration: Sendable, Equatable {
    static let defaultModelID = "mlx-community/gemma-4-e2b-it-4bit"
    static let defaultRequestTimeout: TimeInterval = 120

    let modelID: String
    let requestTimeout: TimeInterval
    let huggingFaceToken: String?

    func makeHubClient() -> HubClient {
        let sessionConfiguration = URLSessionConfiguration.default
        sessionConfiguration.timeoutIntervalForRequest = requestTimeout
        sessionConfiguration.timeoutIntervalForResource = max(requestTimeout, 3600)
        let session = URLSession(configuration: sessionConfiguration)

        if let huggingFaceToken {
            return HubClient(
                session: session,
                host: HubClient.defaultHost,
                bearerToken: huggingFaceToken
            )
        }
        return HubClient(session: session)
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
