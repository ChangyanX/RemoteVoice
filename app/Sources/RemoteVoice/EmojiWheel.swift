import AppKit
import SwiftUI

/// On-screen emoji wheel: opened while a button bound to `emojiWheel` is held, steered by sliding on the
/// touch surface, and closed on release (types the picked emoji; no pick = cancel). Main thread only,
/// except `steer`, which may be called from any thread.
final class EmojiWheel {
    final class State: ObservableObject {
        @Published var emoji: [String] = []
        @Published var selected: Int?
    }

    /// Finger displacement needed before a sector is picked (pad units; the pad is about 1 wide).
    static let threshold: Float = 0.12

    /// Sector for a displacement: 0 is straight up, counting clockwise; nil inside the dead zone.
    static func sector(dx: Float, dy: Float, count: Int, threshold: Float = threshold) -> Int? {
        guard count > 0, hypot(dx, dy) >= threshold else { return nil }
        var angle = atan2(dx, dy)                       // 0 = up, clockwise positive
        if angle < 0 { angle += 2 * .pi }
        let width = 2 * Float.pi / Float(count)
        return Int((angle + width / 2) / width) % count
    }

    var onPick: (String) -> Void = { _ in }
    private let state = State()
    private var panel: NSPanel?
    private(set) var isOpen = false

    func open(_ emoji: [String]) {
        let items = emoji.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !items.isEmpty else { return }
        state.emoji = items
        state.selected = nil
        isOpen = true
        let size = NSSize(width: 320, height: 320)
        let panel = self.panel ?? {
            let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.level = .statusBar
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            p.contentView = NSHostingView(rootView: WheelView(state: state))
            self.panel = p
            return p
        }()
        let screen = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2,
                              width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
    }

    func steer(dx: Float, dy: Float) {
        DispatchQueue.main.async { [self] in
            guard isOpen else { return }
            let pick = Self.sector(dx: dx, dy: dy, count: state.emoji.count)
            if pick != state.selected { state.selected = pick }
        }
    }

    /// Closes the wheel and types the pick, if any.
    func close() {
        guard isOpen else { return }
        isOpen = false
        panel?.orderOut(nil)
        if let i = state.selected, state.emoji.indices.contains(i) {
            Log.info("emoji wheel: \(state.emoji[i])")
            onPick(state.emoji[i])
        } else {
            Log.info("emoji wheel: cancelled")
        }
    }
}

private struct WheelView: View {
    @ObservedObject var state: EmojiWheel.State

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            let count = state.emoji.count
            ZStack {
                Circle().fill(.ultraThinMaterial)
                Circle().fill(Color.black.opacity(0.35))
                ForEach(Array(state.emoji.enumerated()), id: \.offset) { i, emoji in
                    let angle = Double(i) / Double(max(count, 1)) * 2 * .pi
                    let on = state.selected == i
                    Text(emoji)
                        .font(.system(size: on ? 52 : 38))
                        .frame(width: 70, height: 70)
                        .background(Circle().fill(on ? Color.accentColor.opacity(0.85) : .clear))
                        .offset(x: sin(angle) * r * 0.7, y: -cos(angle) * r * 0.7)
                        .animation(.easeOut(duration: 0.08), value: on)
                }
                VStack(spacing: 2) {
                    if let i = state.selected, state.emoji.indices.contains(i) {
                        Text(L("松开发送")).font(.system(size: 13, weight: .semibold))
                    } else {
                        Text(L("滑动选择")).font(.system(size: 13, weight: .semibold))
                        Text(L("直接松开取消")).font(.system(size: 11))
                    }
                }
                .foregroundStyle(.white)
            }
        }
        .padding(4)
    }
}
