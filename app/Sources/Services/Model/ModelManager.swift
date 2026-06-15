import Foundation

@MainActor
final class ModelManager: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case downloading
        case retryingDownload(reason: String)
        case downloaded
        case loading
        case ready
        case unavailable(reason: String)

        var description: String {
            switch self {
            case .idle:
                return "Idle"
            case .checking:
                return "Checking model..."
            case .downloading:
                return "Downloading model..."
            case .retryingDownload(let reason):
                return "Retrying download: \(reason)"
            case .downloaded:
                return "Model downloaded"
            case .loading:
                return "Loading model..."
            case .ready:
                return "Ready"
            case .unavailable(let reason):
                return "Unavailable: \(reason)"
            }
        }

        var isDownloadInProgress: Bool {
            switch self {
            case .downloading, .retryingDownload:
                return true
            case .idle, .checking, .downloaded, .loading, .ready, .unavailable:
                return false
            }
        }

        var showsDownloadActivityIndicator: Bool {
            switch self {
            case .checking, .downloading, .retryingDownload, .loading:
                return true
            case .idle, .downloaded, .ready, .unavailable:
                return false
            }
        }

        var isDownloadActionEnabled: Bool {
            switch self {
            case .idle, .unavailable:
                return true
            case .checking, .downloading, .retryingDownload, .downloaded, .loading, .ready:
                return false
            }
        }

        var downloadActionTitle: String {
            switch self {
            case .checking:
                return "Checking Model"
            case .downloading:
                return "Downloading Model"
            case .retryingDownload:
                return "Retrying Download"
            case .downloaded:
                return "Model Downloaded"
            case .loading:
                return "Loading Model"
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

    func markRetryingDownload(reason: String) {
        status = .retryingDownload(reason: reason)
    }

    func updateDownloadProgress(_ progress: Double?) {
        downloadProgress = progress.map(Self.clampedProgress)
    }

    func markDownloaded() {
        status = .downloaded
        downloadProgress = nil
    }

    func markLoading() {
        status = .loading
        downloadProgress = nil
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
