// 反射还在跑的时候，画面变了：按钮改成“删除”、画出来的按钮改字、同一应用换了窗口。把真正收到的点击和按键记到 /tmp/dive-程序名.jsonl。
// 用法：TurnLab [几秒后按钮改成删除，0 不改] [几秒后换窗口，0 不换] [按钮上的字]。复制一份叫 TelegramLab 就会被当成聊天应用。
import AppKit
let A = CommandLine.arguments, me = (A[0] as NSString).lastPathComponent, out = "/tmp/dive-\(me).jsonl", t0 = Date()
let turn = A.count > 1 ? Double(A[1])! : 0, swap = A.count > 2 ? Double(A[2])! : 0, first = A.count > 3 ? A[3] : "继续"
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
FileManager.default.createFile(atPath: out, contents: Data())
func log(_ d: [String: Any]) { var d = d; d["t"] = Int(Date().timeIntervalSince(t0) * 1000); guard let j = try? JSONSerialization.data(withJSONObject: d), let h = FileHandle(forWritingAtPath: out) else { return }; h.seekToEndOfFile(); h.write(j + Data("\n".utf8)); try? h.close() }
final class Drawn: NSView {
    var label = "继续" { didSet { needsDisplay = true } }
    override func isAccessibilityElement() -> Bool { false }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func draw(_ r: NSRect) { NSColor.systemBlue.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill(); (label as NSString).draw(at: NSPoint(x: 38, y: 16), withAttributes: [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.white]) }
    override func mouseUp(with e: NSEvent) { log(["ev": "drawn", "label": label]) }
}
final class B: NSButton { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
final class T: NSObject { @objc func hit(_ b: NSButton) { log(["ev": "button", "label": b.title, "win": b.window?.title ?? ""]) } }
let tg = T(), screen = NSScreen.screens[0].visibleFrame
func make(_ title: String, _ label: String) -> (NSWindow, B, Drawn) {
    let w = NSWindow(contentRect: NSRect(x: screen.minX + 40, y: screen.minY + 40, width: 640, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
    w.title = title; w.isReleasedWhenClosed = false
    let b = B(title: label, target: tg, action: #selector(T.hit)); b.frame = NSRect(x: 80, y: 180, width: 140, height: 40)
    let d = Drawn(frame: NSRect(x: 380, y: 170, width: 130, height: 56)); d.label = label
    let f = NSTextField(string: "写了一半的话"); f.frame = NSRect(x: 80, y: 60, width: 420, height: 28)
    for v in [b, d, f] as [NSView] { w.contentView!.addSubview(v) }
    return (w, b, d)
}
let (w, b, d) = make("第一个窗口", first)
w.orderBack(nil); app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w])
NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in log(["ev": "key", "code": Int(e.keyCode), "app": me]); return e }
func at(_ v: NSView) -> [Double] { let r = v.convert(v.bounds, to: nil), h = w.frame.height; return [Double(r.midX / w.frame.width) * 1000, Double((h - r.midY) / h) * 1000] }
log(["ev": "at", "button": at(b), "drawn": at(d)])
if turn > 0 { Timer.scheduledTimer(withTimeInterval: turn, repeats: false) { _ in b.title = "删除"; d.label = "删除"; log(["ev": "turned"]) } }
if swap > 0 { Timer.scheduledTimer(withTimeInterval: swap, repeats: false) { _ in
    let (w2, _, _) = make("第二个窗口", "保存"); w2.orderBack(nil); objc_setAssociatedObject(app, "w2", w2, .OBJC_ASSOCIATION_RETAIN); app.setAccessibilityWindows([w2, w]); app.setAccessibilityMainWindow(w2); log(["ev": "swapped"]) } }
DispatchQueue.main.asyncAfter(deadline: .now() + 40) { exit(0) }
app.run()
