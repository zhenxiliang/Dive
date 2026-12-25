// 三种假窗口，压在最底层，不抢焦点，什么真东西都不碰。用法：DeskLab table|form|down [活多少秒] [down：几秒下完]
// table：能打字的空表格，内容一变就把整张表记到 /tmp/dive-程序名.jsonl：{rows}。form：一张填错了几处的报销单。down：一个会走完的下载。
import AppKit
let A = CommandLine.arguments, me = (A[0] as NSString).lastPathComponent, out = "/tmp/dive-\(me).jsonl", mode = A.count > 1 ? A[1] : "table", life = A.count > 2 ? Double(A[2])! : 300, span = A.count > 3 ? Double(A[3])! : 60
let app = NSApplication.shared; app.setActivationPolicy(.prohibited); FileManager.default.createFile(atPath: out, contents: Data())
func log(_ d: [String: Any]) { guard let j = try? JSONSerialization.data(withJSONObject: d), let h = FileHandle(forWritingAtPath: out) else { return }; h.seekToEndOfFile(); h.write(j + Data("\n".utf8)); try? h.close() }
final class F: NSTextField { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
final class B: NSButton { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
let s = NSScreen.screens[0].visibleFrame
func window(_ t: String, _ w: Double, _ h: Double, _ dx: Double) -> NSWindow { let x = NSWindow(contentRect: NSRect(x: s.minX + dx, y: s.minY + 40, width: w, height: h), styleMask: [.titled], backing: .buffered, defer: false); x.title = t; x.isReleasedWhenClosed = false; return x }
var w: NSWindow! = nil, keep: [AnyObject] = []
func label(_ t: String, _ x: Double, _ y: Double, _ width: Double = 200, _ size: Double = 15) -> NSTextField { let l = NSTextField(labelWithString: t); l.font = .systemFont(ofSize: size); l.frame = NSRect(x: x, y: y, width: width, height: size + 9); w.contentView!.addSubview(l); return l }
switch mode {
case "form":
    w = window("报销单", 640, 560, 60); _ = label("报销单", 40, 510, 200, 22)
    let rows = [("姓名", "陈晓"), ("手机号", "1381234567"), ("邮箱", "chenxiao@example.com"), ("出差开始", "2026-12-15"), ("出差结束", "2026-12-08"), ("交通费", "120"), ("餐饮费", "80"), ("住宿费", "300"), ("合计", "480")]
    for (i, r) in rows.enumerated() { let y = 460.0 - Double(i) * 46; _ = label(r.0, 40, y, 110); let f = F(string: r.1); f.font = .systemFont(ofSize: 15); f.frame = NSRect(x: 160, y: y - 2, width: 300, height: 28); f.setAccessibilityLabel(r.0); w.contentView!.addSubview(f) }
case "down":
    w = window("下载", 620, 240, 80); let name = label("macOS 恢复镜像.dmg", 30, 180, 500, 18), bar = NSProgressIndicator(frame: NSRect(x: 30, y: 130, width: 560, height: 20)), told = label("", 30, 90, 560)
    bar.isIndeterminate = false; bar.maxValue = 100; w.contentView!.addSubview(bar); keep = [name, bar, told]; let t0 = Date(); var done = false
    let t = Timer(timeInterval: 0.5, repeats: true) { _ in
        let k = min(1, Date().timeIntervalSince(t0) / span); bar.doubleValue = k * 100
        told.stringValue = k < 1 ? "已下载 \(Int(k * 812)) MB / 812 MB，还剩 \(Int((1 - k) * span)) 秒" : "下载完成，812 MB"
        if k >= 1, !done { done = true; log(["done": Date().timeIntervalSince1970]) }
    }
    RunLoop.main.add(t, forMode: .common)
default:
    w = window("联系表", 760, 520, 560); let heads = ["用途", "邮箱", "备注"]; var cells: [[F]] = []
    for (c, h) in heads.enumerated() { let l = label(h, 24 + Double(c) * 240, 484, 200); l.font = .boldSystemFont(ofSize: 15) }
    final class D: NSObject, NSTextFieldDelegate { var all: () -> Void = {}; func controlTextDidChange(_ n: Notification) { all() }; func controlTextDidEndEditing(_ n: Notification) { all() } }
    let d = D(); keep = [d]
    for r in 0..<14 { var row: [F] = []; for c in 0..<3 { let f = F(string: ""); f.font = .systemFont(ofSize: 14); f.frame = NSRect(x: 20 + Double(c) * 240, y: 448 - Double(r) * 32, width: 236, height: 27); f.setAccessibilityLabel("\(heads[c]) 第\(r + 1)行"); f.delegate = d; w.contentView!.addSubview(f); row.append(f) }; cells.append(row) }
    var was = ""; let see = { let v = cells.map { $0.map(\.stringValue) }.filter { !$0.joined().isEmpty }, k = "\(v)"; if k != was { was = k; log(["rows": v]) } }
    d.all = see; let t = Timer(timeInterval: 0.3, repeats: true) { _ in see() }; RunLoop.main.add(t, forMode: .common)
}
w.orderBack(nil); app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w]); log(["ready": true])
DispatchQueue.main.asyncAfter(deadline: .now() + life) { exit(0) }
app.run()
