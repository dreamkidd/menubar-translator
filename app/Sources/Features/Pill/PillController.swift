import AppKit
import SwiftUI

@MainActor
final class PillController {
    private var window: PillWindow?
    private var keyMonitor: Any?
    private let viewModel: PillViewModel
    private let pillSize = CGSize(width: 420, height: 56)

    var onInsert: ((IntentResult) -> Void)?
    var onCopy: ((IntentResult) -> Void)?
    var onClose: (() -> Void)?
    var onCycleIntent: (() -> Void)?

    init(viewModel: PillViewModel) {
        self.viewModel = viewModel
    }

    func present() {
        let window = self.window ?? makeWindow()
        self.window = window

        let hostedView = PillView(
            viewModel: viewModel,
            onInsert: { [weak self] in self?.handleInsert() },
            onCopy: { [weak self] in self?.handleCopy() },
            onClose: { [weak self] in self?.dismiss() }
        )
        window.contentView = NSHostingView(rootView: hostedView)

        let mouse = NSEvent.mouseLocation
        let keyWindowFrame = NSApp.keyWindow?.frame
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let targetFrame = PillPositioner.frame(
            pillSize: pillSize,
            mouseLocation: mouse,
            keyWindowFrame: keyWindowFrame,
            screenFrame: screenFrame
        )
        window.place(frame: targetFrame)
        window.orderFrontRegardless()
        window.makeKey()

        installKeyMonitor()
    }

    func dismiss() {
        removeKeyMonitor()
        window?.orderOut(nil)
        viewModel.reset()
        onClose?()
    }

    private func makeWindow() -> PillWindow {
        PillWindow(contentSize: pillSize)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event: event)
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func handle(event: NSEvent) -> NSEvent? {
        let keyCode = event.keyCode
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        switch keyCode {
        case 36, 76: // Return / keypad Enter
            handleInsert()
            return nil
        case 53: // Escape
            dismiss()
            return nil
        case 48: // Tab
            viewModel.cycleIntent()
            onCycleIntent?()
            return nil
        case 8 where modifiers.contains(.command): // Cmd+C
            handleCopy()
            return nil
        default:
            return event
        }
    }

    private func handleInsert() {
        guard let result = viewModel.latestResult else { return }
        onInsert?(result)
        dismiss()
    }

    private func handleCopy() {
        guard let result = viewModel.latestResult else { return }
        onCopy?(result)
        dismiss()
    }
}
