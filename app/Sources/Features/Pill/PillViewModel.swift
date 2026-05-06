import Foundation
import SwiftUI

@MainActor
final class PillViewModel: ObservableObject {
    @Published var state: PillState = .idle
    @Published var activeIntent: Intent
    @Published var latestResult: IntentResult?
    @Published var allowedIntents: [Intent] = Intent.allCases

    private let engine: any IntentEngine
    private var currentTask: Task<Void, Never>?

    init(engine: any IntentEngine, defaultIntent: Intent) {
        self.engine = engine
        self.activeIntent = defaultIntent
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
                    self.latestResult = result
                    self.state = .ready(preview: result.output)
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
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
        latestResult = nil
        state = .error(message)
    }

    func reset() {
        currentTask?.cancel()
        state = .idle
        latestResult = nil
    }
}
