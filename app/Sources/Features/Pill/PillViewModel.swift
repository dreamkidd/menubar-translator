import Combine
import Foundation
import SwiftUI

@MainActor
final class PillViewModel: ObservableObject {
    @Published var state: PillState = .idle
    @Published var activeIntent: Intent
    @Published var latestResult: IntentResult?
    @Published var allowedIntents: [Intent] = Intent.allCases

    private let engine: any IntentEngine
    private var modelStatusCancellable: AnyCancellable?
    private var currentTask: Task<Void, Never>?

    init(
        engine: any IntentEngine,
        defaultIntent: Intent,
        modelManager: ModelManager? = nil
    ) {
        self.engine = engine
        self.activeIntent = defaultIntent
        self.modelStatusCancellable = modelManager?.$status.sink { [weak self] status in
            self?.applyModelStatus(status)
        }
    }

    @discardableResult
    func run(request: IntentRequest) -> Task<Void, Never> {
        currentTask?.cancel()
        state = .thinking

        let engine = self.engine
        let task = Task<Void, Never> { [weak self] in
            do {
                let result = try await engine.execute(request)
                await MainActor.run {
                    guard let self else { return }
                    self.currentTask = nil
                    self.latestResult = result
                    self.state = .ready(preview: result.output)
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.currentTask = nil
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    self.state = .error(message)
                }
            }
        }

        currentTask = task
        return task
    }

    func cycleIntent() {
        guard !allowedIntents.isEmpty,
              let currentIndex = allowedIntents.firstIndex(of: activeIntent) else {
            return
        }

        let nextIndex = (currentIndex + 1) % allowedIntents.count
        activeIntent = allowedIntents[nextIndex]
    }

    func showError(_ message: String) {
        currentTask?.cancel()
        currentTask = nil
        latestResult = nil
        state = .error(message)
    }

    func reset() {
        currentTask?.cancel()
        currentTask = nil
        state = .idle
        latestResult = nil
    }

    private func applyModelStatus(_ status: ModelManager.Status) {
        guard currentTask != nil else { return }

        switch status {
        case .idle, .checking, .downloaded, .ready:
            break
        case .downloading, .retryingDownload:
            state = .downloading
        case .loading:
            state = .loading
        case .unavailable(let reason):
            state = .error(reason)
        }
    }
}
