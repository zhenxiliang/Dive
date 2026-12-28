import AppKit
// 真的系统存盘窗口、真的子菜单。窗口在屏幕外面，不抢键盘。参数：记录文件 存活秒数 [sheet|modal]
final class Far: NSWindow { override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }; override var canBecomeKey: Bool { true } }
let out = CommandLine.arguments[1], life = Double(CommandLine.arguments[2]) ?? 30
func log(_ s: String) { if let h = FileHandle(forWritingAtPath: out) { h.seekToEndOfFile(); h.write((s + "\n").data(using: .utf8)!); h.closeFile() } else { try? (s + "\n").write(toFile: out, atomically: true, encoding: .utf8) } }
@MainActor final class D: NSObject, NSApplicationDelegate {
    var w: Far!, t: NSTextView!
    @objc func make(_ i: NSMenuItem) { log("新建日历：" + i.title) }
    @objc func plain(_ i: NSMenuItem) { log("点了：" + i.title) }
    @objc func save(_ i: Any?) {
        let p = NSSavePanel(); p.nameFieldStringValue = "未命名.txt"; p.directoryURL = URL(fileURLWithPath: NSTemporaryDirectory()); log("存盘窗口开了")
        p.beginSheetModal(for: w) { r in guard r == .OK, let u = p.url else { log("存盘取消"); return }; try? self.t.string.write(to: u, atomically: true, encoding: .utf8); log("存到：" + u.path) }
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        let m = NSMenu(), a = NSMenuItem(), f = NSMenuItem(title: "File", action: nil, keyEquivalent: ""), am = NSMenu(), fm = NSMenu(title: "File"); a.submenu = am; f.submenu = fm; m.addItem(a); m.addItem(f)
        am.addItem(withTitle: "About SaveLab", action: nil, keyEquivalent: "")
        let c = NSMenuItem(title: "New Calendar", action: nil, keyEquivalent: ""), cm = NSMenu(); c.submenu = cm; for x in ["On My Mac", "Work Account"] { cm.addItem(withTitle: x, action: #selector(make), keyEquivalent: "").target = self }
        fm.addItem(c); fm.addItem(withTitle: "Mark Done", action: #selector(plain), keyEquivalent: "d").target = self
        let s = fm.addItem(withTitle: "Save As…", action: #selector(save), keyEquivalent: "S"); s.target = self; NSApp.mainMenu = m
        w = Far(contentRect: NSRect(x: -4000, y: 200, width: 900, height: 700), styleMask: [.titled, .resizable], backing: .buffered, defer: false); w.title = "SaveLab 草稿"; w.hasShadow = false; w.alphaValue = 0; w.setFrameOrigin(NSPoint(x: -4000, y: 200))
        t = NSTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 700)); t.string = "第一行"; w.contentView = t; w.orderFrontRegardless(); w.setFrameOrigin(NSPoint(x: -4000, y: 200)); guard w.frame.maxX < 0 else { exit(3) }; w.alphaValue = 1; w.makeFirstResponder(t); log("好了")
        DispatchQueue.main.asyncAfter(deadline: .now() + life) { exit(0) }
    }
}
MainActor.assumeIsolated { let a = NSApplication.shared; a.setActivationPolicy(.prohibited); let d = D(); a.delegate = d; withExtendedLifetime(d) { a.run() } }
