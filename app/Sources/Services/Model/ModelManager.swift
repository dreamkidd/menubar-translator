import Foundation

@MainActor
final class ModelManager: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case downloading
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
