import AppKit
import SwiftUI

/// What Dive says back, shown where the person is looking rather than up in the bar.
@MainActor final class BubbleModel: ObservableObject {
    @Published var text = ""
    @Published var asking = false
    /// A result card: title plus rows. Empty for plain speech.
    @Published var rows: [String] = []
    @Published var hover = false
    @Published var width: CGFloat = 0
    /// How large the person wants it. Read when something is shown, so that a change is seen the next time.
    @Published var scale: CGFloat = 1
    var size: CGFloat { (text.count > 60 ? 15 : 17) * scale }
    /// More than fits on the screen: it scrolls.
    @Published var tall = false
    @Published var room: CGFloat = 400
    var close: () -> Void = {}
}

struct BubbleView: View {
    @ObservedObject var m: BubbleModel
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "seal.fill").font(.system(size: 17)).foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 3)
                Spacer(minLength: 0)
                Group {
                    chip("doc.on.doc", "拷贝") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(m.text, forType: .string) }
                    chip("xmark", "关闭") { m.close() }
                }
                .opacity(m.hover || !m.rows.isEmpty ? 1 : 0)
            }
            .padding(.horizontal, 12).frame(width: max(m.width + 36, 96))
            Group {
                if m.rows.isEmpty {
                    Text(m.text).font(.system(size: m.size, weight: .medium)).lineSpacing(4 * m.scale).fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 9 * m.scale) {
                        Text(m.rows[0]).font(.system(size: 14 * m.scale, weight: .semibold)).foregroundStyle(.white.opacity(0.62)).fixedSize(horizontal: false, vertical: true)
                        if m.tall { ScrollView { list }.frame(height: m.room) } else { list }
                    }
                }
            }
            .frame(width: m.width, alignment: .leading)
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black).gesture(WindowDragGesture()).allowsWindowActivationEvents(true))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(m.asking ? Color.orange : .white.opacity(0.18), lineWidth: m.asking ? 1.5 : 1).allowsHitTesting(false))
        }
        .padding(8)
        .onHover { m.hover = $0 }
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 7 * m.scale) {
            ForEach(Array(m.rows.dropFirst().enumerated()), id: \.offset) { _, r in Text(r).font(.system(size: 16 * m.scale, weight: .medium)).fixedSize(horizontal: false, vertical: true) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func chip(_ n: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: n).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).frame(width: 20, height: 20).background(Circle().fill(.black)) }
            .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

@MainActor final class Bubble {
    private let m = BubbleModel()
    private let panel: NSPanel
    private let host: NSHostingView<BubbleView>
    private var hide: Task<Void, Never>?
    private var origin = CGPoint.zero
    /// Last place Dive acted, in global top-left coordinates.
    var acted: (CGPoint, Double)?

    init() {
        host = FirstClickView(rootView: BubbleView(m: m))
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .statusBar; panel.hidesOnDeactivate = false; panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = host
        m.close = { [weak self] in self?.dismiss() }
    }
    /// Cocoa coordinates of the spot the person is most likely looking at.
    private func focus() -> CGPoint {
        let h = NSScreen.screens.first?.frame.height ?? 0
        if let (p, t) = acted, nowMs() - t < 5000 { return CGPoint(x: p.x + 26, y: h - p.y - 26) }
        let still = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved)
        if still < 20 { let p = NSEvent.mouseLocation; return CGPoint(x: p.x + 18, y: p.y - 18) }
        if let f = NSWorkspace.shared.frontmostApplication, let w = AX.mainWindow(f.processIdentifier) {
            let r = AX.rect(w)
            if r.width > 200 { return CGPoint(x: r.midX - 160, y: h - r.minY - r.height * 0.62) }
        }
        let s = NSScreen.main?.visibleFrame ?? .zero
        return CGPoint(x: s.midX - 160, y: s.minY + s.height * 0.4)
    }
    /// Results stay until closed or until the next request.
    func show(card: [String], force: Bool = false) {
        guard let t = card.first else { return }
        if card.count == 1 { show(t); return }
        guard !Prefs.headless || force else { return }
        hide?.cancel()
        if !panel.isVisible { origin = focus() }
        m.scale = Prefs.letters; m.rows = card; m.text = card.joined(separator: "\n"); m.asking = false
        fit(card.dropFirst().map { ($0, 16 * m.scale) } + [(t, 14 * m.scale)])
    }
    /// `more` keeps the bubble in place while the sentence is still being written.
    func show(_ s: String, asking: Bool = false, more: Bool = false) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !Prefs.headless else { return }
        hide?.cancel()
        if !panel.isVisible || (m.text != t && !t.hasPrefix(m.text)) { origin = focus() }
        m.scale = Prefs.letters; m.rows = []; m.text = t; m.asking = asking
        fit([(t, m.size)])
        if more { return }
        hide = Task { [weak self] in
            // About as long as it takes to read, and never while the pointer rests on it.
            var left = asking ? 25.0 : max(4, Double(t.count) * 0.16 + 2.5)
            while left > 0, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(250)); if self?.m.hover != true { left -= 0.25 } }
            if !Task.isCancelled { self?.dismiss() }
        }
    }
    private func fit(_ lines: [(String, CGFloat)]) {
        let w = lines.map { NSAttributedString(string: $0.0, attributes: [.font: NSFont.systemFont(ofSize: $0.1, weight: .semibold)]).boundingRect(with: NSSize(width: 100_000, height: 100_000), options: .usesLineFragmentOrigin).width }.max() ?? 0
        let v = (NSScreen.screens.first { $0.frame.contains(origin) } ?? NSScreen.main)?.visibleFrame ?? .zero
        m.width = min(440 * min(1.8, m.scale), v.width - 80, ceil(w) + 4); m.tall = false
        host.layoutSubtreeIfNeeded()
        if !m.rows.isEmpty, host.fittingSize.height > v.height * 0.72 { m.room = v.height * 0.72 - 90; m.tall = true; host.layoutSubtreeIfNeeded() }
        let z = host.fittingSize
        let x = min(max(origin.x, v.minX + 8), v.maxX - z.width - 8), y = min(max(origin.y - z.height, v.minY + 8), v.maxY - z.height - 8)
        panel.setFrame(NSRect(x: x, y: y, width: z.width, height: z.height), display: true)
        panel.invalidateShadow()
        panel.orderFrontRegardless()
    }
    /// Tests only: shows a result card and clicks its close button.
    func pressClose() async -> Bool {
        show(card: ["测试结果", "第一行", "第二行"], force: true)
        try? await Task.sleep(for: .milliseconds(250))
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: panel.frame.width - 30, y: panel.frame.height - 18), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
            try? await Task.sleep(for: .milliseconds(60))
        }
        try? await Task.sleep(for: .milliseconds(200))
        let closed = !panel.isVisible
        dismiss()
        return closed
    }
    func dismiss() { hide?.cancel(); panel.orderOut(nil); m.text = ""; m.rows = []; m.hover = false }
}
