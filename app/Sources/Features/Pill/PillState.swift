import Foundation

enum PillState: Equatable {
    case idle
    case listening
    case thinking
    case downloading
    case loading
    case ready(preview: String)
    case error(String)

    var label: String {
        switch self {
        case .idle:
            return ""
        case .listening:
            return "Listening…"
        case .thinking:
            return "Thinking…"
        case .downloading:
            return "Downloading model…"
        case .loading:
            return "Loading model…"
        case .ready(let preview):
            return preview
        case .error(let message):
            return message
        }
    }

    var isTerminal: Bool {
        switch self {
        case .ready, .error:
            return true
        case .idle, .listening, .thinking, .downloading, .loading:
            return false
        }
    }
}
