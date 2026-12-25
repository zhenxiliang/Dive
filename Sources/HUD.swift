import AppKit
import SwiftUI

@MainActor final class HUDModel: ObservableObject {
    @Published var status = "点麦克风，说出你想做的事"
    @Published var heard = ""
    /// The task in a few words, while there is one.
    @Published var task = ""
    @Published var phase: Agent.Phase = .idle
    @Published var mic = false
    @Published var level: CGFloat = 0
    @Published var typing = false
    @Published var draft = ""
    @Published var confirm: String?
    /// Where the message in question would go, when the person may say that such messages need no asking from now on.
    @Published var always: String?
    /// Heard, but not taken for a request.
    @Published var offer: String?
    var insist: () -> Void = {}
    /// Something Dive drew is on the screen.
    @Published var inked = false
    var wipe: () -> Void = {}
    var toggleMic: () -> Void = {}
    var send: (String) -> Void = { _ in }
    var stop: () -> Void = {}
    var settings: () -> Void = {}
    /// Shows how the download for listening is getting on.
    var hearing: () -> Void = {}
    var answer: (Bool) -> Void = { _ in }
    var resize: () -> Void = {}
    var focus: () -> Void = {}
}

private let accent = Color(red: 0.36, green: 0.86, blue: 0.78)

struct Orb: View {
    let phase: Agent.Phase, mic: Bool, level: CGFloat
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: phase == .idle && !mic)) { t in
            let s = t.date.timeIntervalSinceReferenceDate
            let busy = phase == .thinking || phase == .acting
            ZStack {
                Circle().fill(AngularGradient(colors: tint, center: .center, angle: .degrees(busy ? s * 220 : s * 30))).blur(radius: 2)
                Circle().fill(.black.opacity(0.55)).padding(mic || busy ? 6 - min(4, level * 60) : 3)
                Image(systemName: phase == .confirming ? "hand.raised.fill" : mic ? "waveform" : "mic.fill")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            }
            .scaleEffect(1 + min(0.14, level * 1.6))
        }
        .frame(width: 38, height: 38)
    }
    var tint: [Color] {
        switch phase {
        case .confirming, .asking: return [.orange, .yellow, .orange]
        case .acting: return [accent, .green, accent]
        case .thinking: return [accent, .blue, .purple, accent]
        default: return mic ? [accent, .blue, accent] : [.gray, .gray.opacity(0.5), .gray]
        }
    }
}

struct IconButton: View {
    let name: String, help: String
    var color: Color = .white.opacity(0.75)
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

/// What is still being fetched for listening. Gone as soon as it is there.
struct Fetching: View {
    @ObservedObject private var ears = EarStore.shared
    @ObservedObject private var ear = Dictation.shared
    let brief: Bool, open: () -> Void
    var body: some View {
        if let (n, p) = ear.progress.map({ ("中文听写", $0) }) ?? ears.progress.map({ ("千问", $0) }) {
            Button(action: open) {
                HStack(spacing: 7) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.2), lineWidth: 3)
                        Circle().trim(from: 0, to: max(0.03, p)).stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                    }
                    .frame(width: 18, height: 18)
                    if !brief { Text("\(n) \(Int(p * 100))%").font(.system(size: 13, weight: .semibold)).monospacedDigit().fixedSize() }
                }
                .frame(minWidth: 26, minHeight: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("正在下载\(n)语音识别，下完自己用上").accessibilityLabel("正在下载\(n)语音识别，\(Int(p * 100))%")
        } else if !ears.note.isEmpty, !Prefs.earDeclined { IconButton(name: "arrow.down.circle.dotted", help: ears.note, color: .orange, action: open) }
    }
}

struct Pill: ButtonStyle {
    let fill: Color, text: Color
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(text).padding(.horizontal, 13).padding(.vertical, 6)
            .background(Capsule().fill(fill.opacity(c.isPressed ? 0.6 : 1)))
    }
}

struct HUDView: View {
    @ObservedObject var m: HUDModel
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                Button { m.toggleMic() } label: { Orb(phase: m.phase, mic: m.mic, level: m.level) }
                    .buttonStyle(.plain).help(m.mic ? "关麦克风" : "开麦克风").accessibilityLabel(m.mic ? "关麦克风" : "开麦克风")
                if m.typing {
                    TextField("想让我做什么？", text: $m.draft).textFieldStyle(.plain).font(.system(size: 15)).focused($focused)
                        .onSubmit { let t = m.draft; m.draft = ""; m.send(t) }
                        .onAppear { focused = true }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(!m.heard.isEmpty ? m.heard : !m.task.isEmpty ? m.task : m.offer ?? m.status).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(m.heard.isEmpty ? .tail : .head)
                        if !m.heard.isEmpty || !m.task.isEmpty || m.offer != nil { Text(m.status).font(.system(size: 11)).foregroundStyle(.white.opacity(0.62)).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if m.offer != nil, m.heard.isEmpty, m.task.isEmpty, !m.typing { Button("做这个") { m.insist() }.buttonStyle(Pill(fill: accent, text: .black)) }
                Fetching(brief: m.phase != .idle || m.offer != nil || m.typing) { m.hearing() }
                if m.inked { IconButton(name: "eraser.fill", help: "擦掉屏幕上画的", color: accent) { m.wipe() } }
                IconButton(name: m.typing ? "xmark" : "keyboard", help: m.typing ? "收起输入框" : "打字") { m.typing.toggle(); m.focus(); m.resize() }
                if m.phase != .idle { IconButton(name: "stop.fill", help: "停止（连按两次 Esc）", color: .red) { m.stop() } }
                IconButton(name: "gearshape", help: "设置") { m.settings() }
            }
            if m.typing && m.phase != .idle { Text(m.status).font(.system(size: 11)).foregroundStyle(.white.opacity(0.62)).lineLimit(1) }
            if let c = m.confirm {
                // What is done in one line, and to what in another.
                let cut = c.firstIndex(of: "：").flatMap { c.distance(from: c.startIndex, to: $0) < 30 ? $0 : nil }
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cut.map { String(c[..<$0]) } ?? c).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        if let cut { Text(c[c.index(after: cut)...]).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 0)
                    Button("取消") { m.answer(false) }.buttonStyle(Pill(fill: .white.opacity(0.16), text: .white))
                    Button(m.always == nil ? "确认" : "发送") { m.answer(true) }.buttonStyle(Pill(fill: .orange, text: .black))
                }
                if let a = m.always {
                    HStack {
                        Text("不想每次都问？").font(.system(size: 12)).foregroundStyle(.white.opacity(0.62)); Spacer()
                        Button("以后在\(a.clipped(16))直接发") { Prefs.direct = Prefs.direct.filter { $0 != a } + [a]; m.answer(true) }.buttonStyle(Pill(fill: .white.opacity(0.16), text: .white))
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(width: 460)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(white: 0.09).opacity(0.96)).gesture(WindowDragGesture()).allowsWindowActivationEvents(true))
        // Decoration only. Without this the outline sits on top and takes every click meant for the buttons.
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.13)).allowsHitTesting(false))
        .padding(6)
    }
}

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
/// The bar is used while another app is in front, so the very first click has to count.
/// Buttons drawn by SwiftUI are not separate views, so a window that moves by its background swallows every press on them.
/// Dragging is therefore a gesture on the backdrop alone, and presses always reach the buttons.
final class FirstClickView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor final class HUD {
    let model = HUDModel()
    private let panel: KeyPanel
    private let host: NSHostingView<HUDView>
    private var waiter: CheckedContinuation<Bool?, Never>?

    init() {
        host = FirstClickView(rootView: HUDView(m: model))
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 472, height: 68), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .statusBar; panel.isMovableByWindowBackground = false; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = host
        panel.title = "Dive"
        model.resize = { [weak self] in DispatchQueue.main.async { self?.fit() } }
        model.focus = { [weak self] in
            guard let self else { return }
            if self.model.typing { self.panel.makeKeyAndOrderFront(nil) } else { self.panel.orderOut(nil); self.panel.orderFrontRegardless() }
        }
        model.answer = { [weak self] in self?.resolve($0) }
        fit(first: true)
        if !Prefs.headless { panel.orderFrontRegardless() }
    }
    func fit(first: Bool = false) {
        host.layoutSubtreeIfNeeded()
        let h = max(56, host.fittingSize.height)
        var f = panel.frame
        let top = f.maxY
        f.size = NSSize(width: 472, height: h)
        if first, let s = Stage.screen?.visibleFrame { f.origin = NSPoint(x: s.midX - 236, y: s.maxY - h - 6) } else { f.origin.y = top - h }
        panel.setFrame(f, display: true)
        panel.invalidateShadow()
    }
    /// Goes to the screen the person is at, to the same place on it. Also when the one it was on has been unplugged.
    func follow() {
        guard !Prefs.headless, let to = Stage.screen else { return }
        let on = NSScreen.screens.max { let a = $0.frame.intersection(panel.frame), b = $1.frame.intersection(panel.frame); return (a.isNull ? 0 : a.width * a.height) < (b.isNull ? 0 : b.width * b.height) }
        let gone = on.map { $0.frame.intersection(panel.frame).isNull } ?? true
        guard gone || on != to else { return }
        panel.setFrame(gone ? CGRect(x: to.visibleFrame.midX - 236, y: to.visibleFrame.maxY - panel.frame.height - 6, width: panel.frame.width, height: panel.frame.height) : Stage.move(panel.frame, from: on!.visibleFrame, to: to.visibleFrame), display: true)
        panel.orderFrontRegardless()
    }
    /// Tests only: shows the real bar for a moment and clicks it the way a person would, without touching the pointer or giving it focus first.
    func press(_ spots: [CGPoint], wait ms: Int, how: String) async -> [String] {
        panel.setFrameOrigin(NSPoint(x: (NSScreen.screens.last?.frame.minX ?? 0) + 8, y: (NSScreen.screens.last?.frame.minY ?? 0) + 8))
        panel.orderFrontRegardless(); defer { panel.orderOut(nil) }
        try? await Task.sleep(for: .milliseconds(300))
        var out: [String] = [], seen = 0
        let watch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { e in seen += 1; return e }
        defer { if let watch { NSEvent.removeMonitor(watch) } }
        for x in spots {
            let at = NSPoint(x: x.x, y: panel.frame.height - x.y), hit = panel.contentView?.hitTest(at).map { "\(type(of: $0))".prefix(40).description } ?? "空"
            seen = 0
            if how == "pid" {
                let h = NSScreen.screens.first?.frame.height ?? 0
                await Input.raw(CGPoint(x: panel.frame.minX + x.x, y: h - (panel.frame.minY + at.y)), pid: getpid(), window: CGWindowID(panel.windowNumber))
            } else {
                for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: t == .leftMouseDown ? 1 : 0)
                    if let e { if how == "send" { panel.sendEvent(e) } else { NSApp.postEvent(e, atStart: false) } }
                    try? await Task.sleep(for: .milliseconds(60))
                }
            }
            try? await Task.sleep(for: .milliseconds(ms))
            out.append("(\(Int(x.x)),\(Int(x.y))) 麦克风\(model.mic ? "开" : "关") 打字\(model.typing ? "开" : "关") 收到事件\(seen) 命中\(hit) key=\(panel.isKeyWindow)")
        }
        return out
    }
    func show() { if !Prefs.headless { panel.orderFrontRegardless() } }
    func openTyping() { model.typing = true; model.focus(); model.resize() }

    var confirming: Bool { waiter != nil }
    /// When the question on the bar appeared.
    private(set) var askedAt = 0.0
    /// nil means nobody answered.
    func confirm(_ s: String, always: String? = nil) async -> Bool? {
        resolve(false)
        model.always = always; model.confirm = s; model.resize(); askedAt = nowMs()
        return await withCheckedContinuation { c in
            waiter = c
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(always == nil ? 25 : 60))
                if self?.model.confirm == s { self?.resolve(nil) }
            }
        }
    }
    func resolve(_ v: Bool?) {
        if model.confirm != nil { model.confirm = nil; model.always = nil; model.resize() }
        let w = waiter; waiter = nil
        w?.resume(returning: v)
    }
}

/// Click-through overlay with Dive's own pointer, one per display.
@MainActor final class Overlay {
    final class Canvas: NSView {
        var pos: CGPoint?, label = "", tap: Double = 0
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) {
            let teal = NSColor(srgbRed: 0.2, green: 0.83, blue: 0.74, alpha: 1)
            guard let c = pos else { return }
            let age = (nowMs() - tap) / 420
            if age >= 0 && age < 1 {
                let d = 12 + 30 * age
                teal.withAlphaComponent(1 - age).setStroke()
                let o = NSBezierPath(ovalIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)); o.lineWidth = 3; o.stroke()
            }
            let shape: [(CGFloat, CGFloat)] = [(0, 0), (0, 19), (5, 14.6), (8.4, 22), (11.6, 20.6), (8.3, 13.4), (14.5, 13)]
            let a = NSBezierPath()
            for (i, q) in shape.enumerated() {
                let z = CGPoint(x: c.x + q.0, y: c.y + q.1)
                if i == 0 { a.move(to: z) } else { a.line(to: z) }
            }
            a.close(); teal.setFill(); a.fill(); NSColor.white.setStroke(); a.lineWidth = 1.6; a.stroke()
            if !label.isEmpty { tag(label, CGPoint(x: c.x + 17, y: c.y + 17), teal) }
        }
        private func tag(_ t: String, _ p: CGPoint, _ c: NSColor) {
            let s = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.black])
            let z = s.size()
            var r = CGRect(x: p.x, y: p.y, width: z.width + 14, height: z.height + 6)
            r.origin.x = min(r.minX, bounds.maxX - r.width - 4); r.origin.y = min(r.minY, bounds.maxY - r.height - 4)
            c.setFill(); NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
            s.draw(at: CGPoint(x: r.minX + 7, y: r.minY + 3))
        }
    }
    private var panes: [(NSPanel, Canvas, CGRect)] = []
    private var at = CGPoint.zero
    private var anim: Task<Void, Never>?
    private var lastUse = 0.0

    init() {
        rebuild()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
    }
    private func rebuild() {
        panes.forEach { $0.0.close() }
        let h = NSScreen.screens.first?.frame.height ?? 0
        panes = NSScreen.screens.map { s in
            let p = NSPanel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true
            p.level = .screenSaver; p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let c = Canvas(frame: NSRect(origin: .zero, size: s.frame.size))
            p.contentView = c
            p.setFrame(s.frame, display: false)
            return (p, c, CGRect(x: s.frame.minX, y: h - s.frame.maxY, width: s.frame.width, height: s.frame.height))
        }
    }
    func move(to p: CGPoint, _ label: String, tap: Bool) {
        guard Prefs.showCursor else { return }
        let from = nowMs() - lastUse > 9000 ? CGPoint(x: p.x - 60, y: p.y + 40) : at
        let t0 = nowMs(), dur = min(200, max(70, hypot(p.x - from.x, p.y - from.y) / 5))
        lastUse = t0
        anim?.cancel()
        anim = Task { [weak self] in
            var hit = false
            while let self, !Task.isCancelled {
                let k = min(1, (nowMs() - t0) / dur), e = 1 - pow(1 - k, 3)
                self.at = CGPoint(x: from.x + (p.x - from.x) * e, y: from.y + (p.y - from.y) * e)
                if k >= 1 && tap && !hit { hit = true; self.panes.forEach { $0.1.tap = nowMs() } }
                self.paint(label)
                if nowMs() - t0 > dur + (tap ? 440 : 20) { break }
                try? await Task.sleep(for: .milliseconds(14))
            }
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { self?.hide() }
        }
    }
    private func paint(_ label: String) {
        for (p, c, f) in panes {
            let inside = f.contains(at)
            c.pos = inside ? CGPoint(x: at.x - f.minX, y: at.y - f.minY) : nil
            c.label = label
            if inside { p.orderFrontRegardless() }
            c.needsDisplay = true
        }
    }
    func hide() { for (p, c, _) in panes { c.pos = nil; c.needsDisplay = true; p.orderOut(nil) } }
}
