// 假的聊天应用：左边选人，下面打字，回车或点“发送”就发出去。把真正发出去的记到 /tmp/dive-程序名.jsonl：{to, text}。
// 复制一份叫 TelegramLab 才会被当成聊天应用。第二个参数写 queue：发出去的先排队，旁边冒出一个 Send now 按钮，输入框里的提示也变了，像有些 AI 助手的窗口。
import AppKit
let me = (CommandLine.arguments[0] as NSString).lastPathComponent, out = "/tmp/dive-\(me).jsonl"
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
FileManager.default.createFile(atPath: out, contents: Data())
func log(_ d: [String: Any]) { guard let j = try? JSONSerialization.data(withJSONObject: d), let h = FileHandle(forWritingAtPath: out) else { return }; h.seekToEndOfFile(); h.write(j + Data("\n".utf8)); try? h.close() }
final class B: NSButton { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
final class F: NSTextField { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
let s = NSScreen.screens[0].visibleFrame, w = NSWindow(contentRect: NSRect(x: s.minX + 40, y: s.minY + 40, width: 760, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
w.title = "聊天"; w.isReleasedWhenClosed = false
let people = ["小王", "妈妈", "项目群"]; var now = "小王", history: [String: [String]] = ["小王": ["小王：晚上一起吃饭吗？"], "妈妈": ["妈妈：周末回不回来"], "项目群": ["老李：大家看下进度"]]
let queue = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "queue"
let fast = B(title: "Send now", target: nil, action: nil)
let title = NSTextField(labelWithString: ""), talk = NSTextField(labelWithString: ""), field = F(string: "")
final class C: NSObject, NSTextFieldDelegate {
    func show() { title.stringValue = now; talk.stringValue = history[now]!.suffix(12).joined(separator: "\n") }
    @objc func pick(_ b: NSButton) { now = b.title; field.stringValue = ""; show(); w.makeFirstResponder(field) }
    @objc func send(_ x: Any?) { let t = field.stringValue; guard !t.isEmpty else { return }; log(["to": now, "text": t]); history[now]!.append("我：" + t + (queue ? "（排队中）" : "")); field.stringValue = ""; if queue { fast.isHidden = false; field.placeholderString = "⌘⏎ to send now" }; show() }
    @objc func hurry(_ x: Any?) { log(["now": true]); fast.isHidden = true; for k in history.keys { history[k] = history[k]!.map { $0.replacingOccurrences(of: "（排队中）", with: "") } }; show() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool { if s == #selector(NSResponder.insertNewline(_:)) { send(nil); return true }; return false }
}
let c = C(); title.font = .boldSystemFont(ofSize: 18); talk.font = .systemFont(ofSize: 15); talk.maximumNumberOfLines = 0
for (i, p) in people.enumerated() { let b = B(title: p, target: c, action: #selector(C.pick)); b.frame = NSRect(x: 14, y: 450 - i * 46, width: 150, height: 36); w.contentView!.addSubview(b) }
title.frame = NSRect(x: 190, y: 474, width: 500, height: 28); talk.frame = NSRect(x: 190, y: 80, width: 540, height: 380); field.frame = NSRect(x: 190, y: 26, width: 450, height: 32); field.placeholderString = "输入消息"; field.delegate = c
let go = B(title: "发送", target: c, action: #selector(C.send)); go.frame = NSRect(x: 655, y: 26, width: 80, height: 32)
fast.target = c; fast.action = #selector(C.hurry); fast.frame = NSRect(x: 640, y: 62, width: 100, height: 28); fast.isHidden = true
for v in [title, talk, field, go, fast] as [NSView] { w.contentView!.addSubview(v) }
c.show(); w.orderBack(nil); app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w]); w.makeFirstResponder(field); log(["ready": true])
DispatchQueue.main.asyncAfter(deadline: .now() + (Double(CommandLine.arguments.dropFirst().first ?? "") ?? 300)) { exit(0) }
app.run()
