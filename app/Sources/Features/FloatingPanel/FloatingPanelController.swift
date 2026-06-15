import AppKit
import SwiftUI

@MainActor
final class FloatingResultPanelWindow: NSPanel {
    init(contentSize: CGSize) {
        super.init(
            contentRect: CGRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        orderOut(sender)
    }
}

@MainActor
final class FloatingPanelController {
    private var panel: NSPanel?

    func show(result: IntentResult) {
        let content = FloatingPanelContent.translation(result)
        showPanel(content: content, copyText: result.output)
    }

    func showMessage(title: String, body: String) {
        let content = FloatingPanelContent.message(title: title, body: body)
        showPanel(content: content, copyText: nil)
    }

    private func showPanel(content: FloatingPanelContent, copyText: String?) {
        if panel == nil {
            panel = makePanel()
        }

        guard let panel else { return }

        let rootView = FloatingResultPanelView(
            content: content,
            onCopy: copyText.map { text in { ClipboardWriter.write(text: text) } },
            onClose: { [weak panel] in panel?.orderOut(nil) }
        )

        panel.contentView = NSHostingView(rootView: rootView)
        position(panel: panel)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makePanel() -> NSPanel {
        FloatingResultPanelWindow(contentSize: CGSize(width: 420, height: 260))
    }

    private func position(panel: NSPanel) {
        guard let screenFrame = NSScreen.main?.visibleFrame else { return }
        let size = panel.frame.size
        let origin = CGPoint(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.midY - size.height / 2
        )
        panel.setFrameOrigin(origin)
    }
}
