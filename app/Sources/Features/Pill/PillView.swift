import SwiftUI

struct PillView: View {
    @ObservedObject var viewModel: PillViewModel
    let onInsert: () -> Void
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            statusDot
            content
            Spacer(minLength: 0)
            intentPills
            keyboardHints
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(height: 56)
        .background(background)
        .overlay(errorOverlay)
        .modifier(shakeOnError)
    }

    private var statusDot: some View {
        Circle()
            .fill(dotColor)
            .frame(width: 10, height: 10)
            .modifier(PulseIfActive(active: isActive))
    }

    private var dotColor: Color {
        switch viewModel.state {
        case .idle:
            return .gray.opacity(0.4)
        case .listening, .thinking, .downloading, .loading:
            return .blue
        case .ready:
            return .green
        case .error:
            return .red
        }
    }

    private var isActive: Bool {
        switch viewModel.state {
        case .listening, .thinking, .downloading, .loading:
            return true
        case .idle, .ready, .error:
            return false
        }
    }

    private var content: some View {
        Text(viewModel.state.label.isEmpty ? " " : viewModel.state.label)
            .font(.system(size: 13))
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private var intentPills: some View {
        HStack(spacing: 4) {
            ForEach(viewModel.allowedIntents) { intent in
                Text(intent.compactDisplayName)
                    .font(.system(size: 10))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(
                        intent == viewModel.activeIntent
                            ? Color.accentColor.opacity(0.3)
                            : Color.secondary.opacity(0.1)
                    )
                    .clipShape(Capsule())
                    .help(intent.displayName)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var keyboardHints: some View {
        HStack(spacing: 8) {
            Text("↵ Insert")
            Text("⎋ Close")
            Text("⌘C Copy")
        }
        .font(.system(size: 9))
        .foregroundStyle(.secondary)
    }

    private var background: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(.ultraThinMaterial)
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }

    @ViewBuilder
    private var errorOverlay: some View {
        if case .error = viewModel.state {
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.red, lineWidth: 2)
        }
    }

    private var shakeOnError: some ViewModifier {
        ShakeOnErrorModifier(state: viewModel.state)
    }
}

private struct PulseIfActive: ViewModifier {
    let active: Bool
    @State private var pulse = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(active && pulse ? 1.3 : 1.0)
            .opacity(active && pulse ? 0.7 : 1.0)
            .animation(
                active
                    ? .easeInOut(duration: 0.6).repeatForever(autoreverses: true)
                    : .default,
                value: pulse
            )
            .onAppear {
                if active {
                    pulse = true
                }
            }
            .onChange(of: active) { _, newValue in
                pulse = newValue
            }
    }
}

private struct ShakeOnErrorModifier: ViewModifier {
    let state: PillState
    @State private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .onChange(of: state) { _, newState in
                if case .error = newState {
                    Task {
                        for delta in [CGFloat(-8), 8, -6, 6, -3, 3, 0] {
                            offset = delta
                            try? await Task.sleep(nanoseconds: 40_000_000)
                        }
                    }
                }
            }
    }
}
