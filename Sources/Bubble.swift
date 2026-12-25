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

/// The screen the person is at: where the pointer has just been moved, or else where the window in front of them is.
@MainActor enum Stage {
    static var screen: NSScreen? {
        let all = NSScreen.screens; guard all.count > 1 else { return all.first }
        let mouse = all.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        if CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 3, let mouse { return mouse }
        if let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != getpid(), let w = AX.mainWindow(f.processIdentifier) {
            let r = AX.rect(w), h = all[0].frame.height, c = CGPoint(x: r.midX, y: h - r.midY)
            if r.width > 100, let s = all.first(where: { $0.frame.contains(c) }) { return s }
        }
        return mouse ?? NSScreen.main ?? all.first
    }
    /// The same place on another screen: as far from the middle and from the top as before, and wholly on it.
    nonisolated static func move(_ f: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
        let x = b.midX + (f.midX - a.midX) / max(1, a.width) * b.width - f.width / 2, y = b.maxY - (a.maxY - f.maxY) - f.height
        return CGRect(x: min(max(x, b.minX + 4), max(b.minX + 4, b.maxX - f.width - 4)), y: min(max(y, b.minY + 4), max(b.minY + 4, b.maxY - f.height - 4)), width: f.width, height: f.height)
    }
}

@MainActor final class Bubble {
    private let m = BubbleModel()
    private let panel: NSPanel
    private let host: NSHostingView<BubbleView>
    private var hide: Task<Void, Never>?
    private var origin = CGPoint.zero
    /// Drawings on the screen, in the same coordinates as the bubble: it stays off them where there is room.
    var drawn: () -> [CGRect] = { [] }
    private var shownAt = -1e12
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
        let s = Stage.screen?.visibleFrame ?? .zero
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
    private var parts: [String] = [], lastAt = -1e12
    nonisolated static func reading(_ s: String) -> Double { (Double(s.count) * 0.11 + 1) * 1000 }
    /// Sentences come while they are still being written, and the end of one may be told after the beginning of the next:
    /// each goes to its own place. No more is kept than can be read in one go.
    nonisolated static func join(_ l: [String], _ t: String, unread: Bool) -> [String] {
        var l = l
        if let i = l.lastIndex(where: { $0.hasPrefix(t) || t.hasPrefix($0) }) { if t.count > l[i].count { l[i] = t }; return l }
        l = unread ? l + [t] : [t]
        while l.count > 1, l.reduce(0, { $0 + $1.count }) > 260 { l.removeFirst() }
        return l
    }
    /// `more` keeps the bubble in place while the sentence is still being written.
    func show(_ s: String, asking: Bool = false, more: Bool = false) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !Prefs.headless else { return }
        hide?.cancel()
        // Said in several goes, faster than anyone reads: what follows goes underneath, not in its place.
        let unread = panel.isVisible && !m.asking && m.rows.isEmpty && !asking && nowMs() - lastAt < Self.reading(parts.last ?? "")
        let had = parts; parts = asking ? [t] : Self.join(parts, t, unread: unread)
        let whole = parts.joined(separator: "\n")
        if !panel.isVisible || had.first != parts.first && !(parts.first ?? "").hasPrefix(had.first ?? "\n") { origin = focus() }
        lastAt = nowMs(); m.scale = Prefs.letters; m.rows = []; m.text = whole; m.asking = asking
        fit([(whole, m.size)])
        if more { return }
        hide = Task { [weak self] in
            // About as long as it takes to read, and never while the pointer rests on it.
            var left = asking ? 25.0 : min(24, max(4, Double(whole.count) * 0.11 + 2.5))
            while left > 0, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(250)); if self?.m.hover != true { left -= 0.25 } }
            if !Task.isCancelled { self?.dismiss() }
        }
    }
    /// Something was drawn after this was said: make way for it.
    private var making = false
    func makeWay() {
        guard panel.isVisible, !making else { return }; making = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }; making = false
            guard panel.isVisible, !m.hover else { return }
            let v = (NSScreen.screens.first { $0.frame.contains(self.origin) } ?? NSScreen.main)?.visibleFrame ?? .zero, l = drawn(), now = panel.frame
            guard l.contains(where: { $0.intersects(now) }) else { return }
            let to = Self.place(now.size, at: origin, in: v, off: l)
            if to != now { panel.setFrame(to, display: true, animate: true) }
        }
    }
    private func fit(_ lines: [(String, CGFloat)]) {
        let w = lines.map { NSAttributedString(string: $0.0, attributes: [.font: NSFont.systemFont(ofSize: $0.1, weight: .semibold)]).boundingRect(with: NSSize(width: 100_000, height: 100_000), options: .usesLineFragmentOrigin).width }.max() ?? 0
        let v = (NSScreen.screens.first { $0.frame.contains(origin) } ?? NSScreen.main)?.visibleFrame ?? .zero
        m.width = min(440 * min(1.8, m.scale), v.width - 80, ceil(w) + 4); m.tall = false
        host.layoutSubtreeIfNeeded()
        if !m.rows.isEmpty, host.fittingSize.height > v.height * 0.72 { m.room = v.height * 0.72 - 90; m.tall = true; host.layoutSubtreeIfNeeded() }
        let z = host.fittingSize
        panel.setFrame(Self.place(z, at: origin, in: v, off: drawn()), display: true)
        panel.invalidateShadow()
        if !panel.isVisible { shownAt = nowMs() }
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
    /// Where it was meant to be, unless a drawing is there and somewhere along the edge is not.
    nonisolated static func place(_ z: CGSize, at o: CGPoint, in v: CGRect, off l: [CGRect]) -> CGRect {
        func fit(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: min(max(x, v.minX + 8), v.maxX - z.width - 8), y: min(max(y, v.minY + 8), v.maxY - z.height - 8), width: z.width, height: z.height) }
        func over(_ r: CGRect) -> CGFloat { l.reduce(0) { let i = $1.intersection(r); return $0 + (i.isNull ? 0 : i.width * i.height) } }
        let first = fit(o.x, o.y - z.height); if over(first) < 1 { return first }
        let edge = [fit(v.midX - z.width / 2, v.minY), fit(v.maxX, v.minY), fit(v.minX, v.minY), fit(v.maxX, v.midY - z.height / 2), fit(v.minX, v.midY - z.height / 2), fit(v.maxX, v.maxY), fit(v.minX, v.maxY)]
        return edge.map { ($0, over($0)) }.min { $0.1 < $1.1 }.map { $0.1 < over(first) * 0.8 ? $0.0 : first } ?? first
    }
    /// They have gone somewhere else, to another app or another desktop: what was said about the last place does not follow them there.
    /// A question stays, and so does a list, which they may want to work through.
    func left() { if panel.isVisible, !m.asking, m.rows.isEmpty, !m.hover, nowMs() - shownAt > 2500 { dismiss() } }
    func dismiss() { hide?.cancel(); panel.orderOut(nil); m.text = ""; m.rows = []; m.hover = false; parts = [] }
}
