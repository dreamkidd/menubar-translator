import XCTest
@testable import Nib

@MainActor
final class PillViewModelTests: XCTestCase {
    private actor ExecutionGate {
        private var continuation: CheckedContinuation<Void, Never>?

        func wait() async {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
            }
        }

        func release() {
            continuation?.resume()
            continuation = nil
        }
    }

    private func makeViewModel(
        engine: any IntentEngine = DefaultIntentEngine(
            backend: MockBackend(),
            registry: IntentRegistry(handlers: [TranslateHandler()])
        ),
        modelManager: ModelManager? = nil
    ) -> PillViewModel {
        PillViewModel(engine: engine, defaultIntent: .translate, modelManager: modelManager)
    }

    func testInitialStateIsIdle() {
        let vm = makeViewModel()
        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.activeIntent, .translate)
    }

    func testRunTransitionsThroughThinkingToReady() async {
        let vm = makeViewModel()
        let task = vm.run(
            request: IntentRequest(
                intent: .translate,
                text: "hello",
                captureSource: .selection,
                deliveryMode: .replaceSelection,
                translateDirection: .englishToChinese,
                translateMode: .quick
            )
        )
        await task.value

        if case .ready(let preview) = vm.state {
            XCTAssertFalse(preview.isEmpty)
        } else {
            XCTFail("expected ready, got \(vm.state)")
        }
        XCTAssertNotNil(vm.latestResult)
    }

    func testRunOnFailureEntersErrorState() async {
        struct FailingEngine: IntentEngine {
            func execute(_ request: IntentRequest) async throws -> IntentResult {
                throw IntentError.backendUnavailable
            }
        }

        let vm = PillViewModel(engine: FailingEngine(), defaultIntent: .translate)
        let task = vm.run(
            request: IntentRequest(
                intent: .translate,
                text: "x",
                captureSource: .selection,
                deliveryMode: .replaceSelection,
                translateDirection: .englishToChinese,
                translateMode: .quick
            )
        )
        await task.value

        if case .error(let message) = vm.state {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("expected error, got \(vm.state)")
        }
    }

    func testCycleIntentMovesToNextInList() {
        let vm = makeViewModel()
        vm.allowedIntents = [.translate, .polish, .shorter]

        XCTAssertEqual(vm.activeIntent, .translate)
        vm.cycleIntent()
        XCTAssertEqual(vm.activeIntent, .polish)
        vm.cycleIntent()
        XCTAssertEqual(vm.activeIntent, .shorter)
        vm.cycleIntent()
        XCTAssertEqual(vm.activeIntent, .translate)
    }

    func testShowErrorClearsLatestResultAndEntersErrorState() {
        let vm = makeViewModel()
        vm.latestResult = IntentResult(
            intent: .translate,
            input: "hello",
            output: "你好",
            backendIdentifier: "mock",
            latencyMs: 12
        )

        vm.showError("Clipboard has no text")

        XCTAssertNil(vm.latestResult)
        if case .error(let message) = vm.state {
            XCTAssertEqual(message, "Clipboard has no text")
        } else {
            XCTFail("expected error, got \(vm.state)")
        }
    }

    func testModelDownloadingStatusReplacesThinkingWhileTaskRuns() async {
        struct BlockingEngine: IntentEngine {
            let gate: ExecutionGate

            func execute(_ request: IntentRequest) async throws -> IntentResult {
                await gate.wait()
                return IntentResult(
                    intent: request.intent,
                    input: request.text,
                    output: "done",
                    backendIdentifier: "mlx:test",
                    latencyMs: 5
                )
            }
        }

        let gate = ExecutionGate()
        let manager = ModelManager()
        let vm = makeViewModel(
            engine: BlockingEngine(gate: gate),
            modelManager: manager
        )

        let task = vm.run(
            request: IntentRequest(
                intent: .translate,
                text: "hello",
                captureSource: .selection,
                deliveryMode: .replaceSelection,
                translateDirection: .englishToChinese,
                translateMode: .quick
            )
        )

        await Task.yield()
        manager.markDownloading()
        await Task.yield()

        XCTAssertEqual(vm.state, .downloading)

        await gate.release()
        await task.value
    }
}
