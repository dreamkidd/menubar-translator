import Foundation

@MainActor
final class TranslationModelManager: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case downloading
        case ready
        case unavailable(reason: String)

        var description: String {
            switch self {
            case .idle:
                return "Idle"
            case .checking:
                return "Checking translation model..."
            case .downloading:
                return "Downloading translation model..."
            case .ready:
                return "Ready"
            case .unavailable(let reason):
                return "Unavailable: \(reason)"
            }
        }

        var isDownloadInProgress: Bool {
            switch self {
            case .downloading:
                return true
            case .idle, .checking, .ready, .unavailable:
                return false
            }
        }

        var showsDownloadActivityIndicator: Bool {
            switch self {
            case .checking, .downloading:
                return true
            case .idle, .ready, .unavailable:
                return false
            }
        }

        var isDownloadActionEnabled: Bool {
            switch self {
            case .idle, .unavailable:
                return true
            case .checking, .downloading, .ready:
                return false
            }
        }

        var downloadActionTitle: String {
            switch self {
            case .checking:
                return "Checking Model"
            case .downloading:
                return "Downloading Model"
            case .ready:
                return "Model Ready"
            case .idle, .unavailable:
                return "Download Model"
            }
        }
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var downloadProgress: Double?

    func markIdle() {
        status = .idle
        downloadProgress = nil
    }

    func markChecking() {
        status = .checking
        downloadProgress = nil
    }

    func markDownloading(progress: Double? = nil) {
        status = .downloading
        downloadProgress = progress.map(Self.clampedProgress)
    }

    func updateDownloadProgress(_ progress: Double?) {
        downloadProgress = progress.map(Self.clampedProgress)
    }

    func markReady() {
        status = .ready
        downloadProgress = nil
    }

    func markUnavailable(reason: String) {
        status = .unavailable(reason: reason)
        downloadProgress = nil
    }

    private static func clampedProgress(_ progress: Double) -> Double {
        min(max(progress, 0), 1)
    }
}
