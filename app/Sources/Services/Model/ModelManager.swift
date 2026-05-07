import Foundation

@MainActor
final class ModelManager: ObservableObject {
    enum Status: Equatable {
        case idle
        case downloading
        case loading
        case ready
        case unavailable(reason: String)

        var description: String {
            switch self {
            case .idle:
                return "Idle"
            case .downloading:
                return "Downloading model..."
            case .loading:
                return "Loading model..."
            case .ready:
                return "Ready"
            case .unavailable(let reason):
                return "Unavailable: \(reason)"
            }
        }
    }

    @Published private(set) var status: Status = .idle

    func markDownloading() {
        status = .downloading
    }

    func markLoading() {
        status = .loading
    }

    func markReady() {
        status = .ready
    }

    func markUnavailable(reason: String) {
        status = .unavailable(reason: reason)
    }
}
