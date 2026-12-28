// 一张像 WPS 的假表格，压在所有窗口最底下，不接鼠标。标准输入：sel 行 列
import AppKit
let heads = ["序号", "姓名", "性别", "手机号", "身份证号", "个人邮箱", "所在城市", "在职状态", "课程领域", "擅长学科", "是否在读", "学历"]
final class V: NSView {
    var sel = (2, 1), zoom: (Double, Double, Double)?; override var isFlipped: Bool { true }
    let x0 = 34.0, y0 = 268.0, h = 14.0, wd = [48.0, 92, 60, 110, 150, 170, 92, 92, 104, 104, 84, 84, 90, 90]
    func rect(_ r: Int, _ c: Int) -> NSRect { NSRect(x: x0 + wd[..<c].reduce(0, +), y: y0 + Double(r) * h, width: wd[c], height: h) }
    func t(_ s: String, _ r: NSRect, _ b: Bool = false, _ c: NSColor = .black) { let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 10.5, weight: b ? .semibold : .regular), .foregroundColor: c]); a.draw(at: NSPoint(x: r.minX + 3, y: r.minY)) }
    override func draw(_ d: NSRect) {
        if let (x, y, k) = zoom { let t = NSAffineTransform(); t.scale(by: k); t.translateX(by: -x, yBy: -y); t.concat() }
        NSColor.white.setFill(); bounds.fill(); NSColor(white: 0.95, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 226).fill()
        for (i, s) in ["开始", "插入", "页面", "公式", "数据", "审阅", "视图"].enumerated() { t(s, NSRect(x: 60 + i * 60, y: 40, width: 50, height: 16)) }
        let L = (0..<14).map { String(UnicodeScalar(65 + $0)!) }; NSColor.white.setFill(); NSRect(x: 8, y: 230, width: 84, height: 18).fill(); t("\(L[sel.1])\(sel.0 + 1)", NSRect(x: 12, y: 232, width: 60, height: 16))
        for c in 0..<14 { let r = rect(-1, c); (c == sel.1 ? NSColor(red: 0.8, green: 0.9, blue: 0.83, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill(); r.fill(); t(L[c], r.offsetBy(dx: r.width / 2 - 8, dy: 0)) }
        for r in 0..<44 { let q = NSRect(x: 0, y: rect(r, 0).minY, width: x0, height: h); (r == sel.0 ? NSColor(red: 0.8, green: 0.9, blue: 0.83, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill(); q.fill(); t("\(r + 1)", q.offsetBy(dx: 6, dy: 0)); for c in 0..<14 { NSColor(white: 0.84, alpha: 1).setStroke(); NSBezierPath.stroke(rect(r, c)) } }
        t("信息登记表", rect(0, 3), true); for (i, s) in heads.enumerated() { t(s, rect(1, i), true) }
        for (i, s) in ["1", "李明", "女", "13800000000", "110101199001010011", "li@example.com", "郑州", "在职", "数学", "数学", "否", "本科"].enumerated() { t(s, rect(2, i)) }
        NSColor(red: 0.1, green: 0.55, blue: 0.3, alpha: 1).setStroke(); let p = NSBezierPath(rect: rect(sel.0, sel.1)); p.lineWidth = 2; p.stroke()
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory); let v = V(), w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1512, height: 915), styleMask: [.titled], backing: .buffered, defer: false)
w.title = "测试表格"; w.contentView = v; w.ignoresMouseEvents = true; w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1); w.setFrameOrigin(NSPoint(x: 0, y: 0)); w.orderFrontRegardless()
FileHandle.standardInput.readabilityHandler = { h in let d = h.availableData; if d.isEmpty { exit(0) }; let a = String(decoding: d, as: UTF8.self).split(separator: "\n").last!.split(separator: " "); if a.count == 4 { let q = a.dropFirst().map { Double($0)! }; DispatchQueue.main.async { v.zoom = q[2] > 1 ? (q[0], q[1], q[2]) : nil; v.needsDisplay = true; print("ok"); fflush(stdout) } } else if a.count == 3 { DispatchQueue.main.async { v.sel = (Int(a[1])!, Int(a[2])!); v.needsDisplay = true; let o = w.contentRect(forFrameRect: w.frame), f = w.frame; print("ok", f.height - o.height, f.height); fflush(stdout) } } }
app.run()
