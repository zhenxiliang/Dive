// 会动的目标，放在最底层，不抢焦点。点中没有由它自己记到 /tmp/dive-move.jsonl。
import AppKit
let A = CommandLine.arguments, mode = A.count > 1 ? A[1] : "line", V = A.count > 2 ? Double(A[2])! : 300, R = A.count > 3 ? Double(A[3])! : 22
let out = "/tmp/dive-move.jsonl"
final class Scene: NSView {
    var hits = 0, glow = 0.0, gaps: [(Double, Double)] = []
    var x = 260.0, y = 240.0, vx = 0.0, vy = 0.0, last = CACurrentMediaTime(), t0 = CACurrentMediaTime()
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    func start() { vx = V * 0.82; vy = V * 0.57; Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [self] _ in step() }.tolerance = 0 }
    func step() {
        let t = CACurrentMediaTime(), d = min(0.05, t - last), W = bounds.width, H = bounds.height; gaps.append((t, t - last)); if gaps.count > 90 { gaps.removeFirst(30) }; last = t
        switch mode {
        case "sine": x += V * (vx < 0 ? -1 : 1) * d; y = H / 2 + sin((t - t0) * 1.9) * H * 0.22; vy = cos((t - t0) * 1.9) * 1.9 * H * 0.22
        case "fall": vx = 0; vy = V; y += V * d; if y > H + R { y = -R; x = .random(in: 80...(W - 80)) }
        default: x += vx * d; y += vy * d
        }
        if x < R + 8 && vx < 0 || x > W - R - 8 && vx > 0 { vx = -vx }
        if mode == "line", y < R + 8 && vy < 0 || y > H - R - 8 && vy > 0 { vy = -vy }
        needsDisplay = true
    }
    override func draw(_ r: NSRect) {
        NSColor(red: 0.125, green: 0.15, blue: 0.18, alpha: 1).setFill(); bounds.fill()
        for i in 0..<26 { NSColor(hue: 0.55 + Double(i % 5) * 0.03, saturation: 0.25, brightness: 0.3 + Double(i % 4) * 0.05, alpha: 1).setFill(); let q = 9.0 + Double(i * 7 % 26); NSBezierPath(ovalIn: NSRect(x: Double(i * 197 % 900), y: Double(i * 331 % 560), width: q * 2, height: q * 2)).fill() }
        ("点中 \(hits) 次" as NSString).draw(at: NSPoint(x: 14, y: 10), withAttributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.white])
        (CACurrentMediaTime() < glow ? NSColor.systemGreen : NSColor(red: 1, green: 0.23, blue: 0.19, alpha: 1)).setFill(); NSBezierPath(ovalIn: NSRect(x: x - R, y: y - R, width: R * 2, height: R * 2)).fill()
        NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: x - R * 0.55, y: y - R * 0.55, width: R * 0.5, height: R * 0.5)).fill()
    }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil), dx = p.x - x, dy = p.y - y, s = max(1, hypot(vx, vy)), d = hypot(dx, dy)
        if d <= R { hits += 1; glow = CACurrentMediaTime() + 1.5 }
        let l = "{\"hit\": \(d <= R), \"d\": \(Int(d)), \"ahead\": \(Int((dx * vx + dy * vy) / s)), \"stall\": \(Int((gaps.filter { CACurrentMediaTime() - $0.0 < 0.4 }.map(\.1).max() ?? 0) * 1000))}\n"
        if let h = FileHandle(forWritingAtPath: out) { h.seekToEndOfFile(); h.write(Data(l.utf8)); try? h.close() }
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let f = NSScreen.screens[0].visibleFrame, w = NSWindow(contentRect: NSRect(x: f.minX + 40, y: f.minY + 40, width: 900, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
w.title = "会动的目标"; let v = Scene(); w.contentView = v; w.isReleasedWhenClosed = false; w.orderBack(nil); v.start()
app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w])
FileManager.default.createFile(atPath: out, contents: Data())
let busy = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "测动态目标，不能被系统降速")
DispatchQueue.main.asyncAfter(deadline: .now() + 170) { exit(0) }
app.run()
