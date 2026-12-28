// 字只画在图上的几种画面，按右方向键换下一张。辅助功能只说得出一部分，或者什么都说不出。用法：PrintLab 秒数 Dive的进程号。右下角的小窗口，在所有窗口后面。
// 只用拿不到键盘的普通窗口，绝不用浮动面板：面板不激活应用也会抢走真键盘。收到不是那个 Dive 发来的按键，或者被切到前台，立刻退出，什么都不记。
import AppKit
let A = CommandLine.arguments, app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let f = NSScreen.screens[0].visibleFrame, w = W(contentRect: NSRect(x: f.maxX - 770, y: f.minY + 10, width: 760, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
final class W: NSWindow { override var canBecomeKey: Bool { false }; override var canBecomeMain: Bool { false } }
final class D: NSView { let f: (NSRect) -> Void; init(_ r: NSRect, _ f: @escaping (NSRect) -> Void) { self.f = f; super.init(frame: r) }; required init?(coder: NSCoder) { nil }; override var isFlipped: Bool { true }; override func isAccessibilityElement() -> Bool { false }; override func draw(_ r: NSRect) { f(bounds) } }
func put(_ s: String, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat = 14, _ c: NSColor = .black) { (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: z), .foregroundColor: c]) }
func fill(_ r: NSRect, _ c: NSColor = .white) { c.setFill(); r.fill() }
func label(_ v: NSView, _ t: String, _ x: CGFloat, _ y: CGFloat, _ wide: CGFloat) { let l = NSTextField(labelWithString: t); l.font = .systemFont(ofSize: 13); l.frame = NSRect(x: x, y: y, width: wide, height: 18); v.addSubview(l) }
let worn = ["旧单据 出厂编号 60893586", "毛重 18365 公斤 共 836 箱", "封条 5530868 读数 083658", "尿酸 368 血糖 5.68", "型号 KBF-8036", "电话 13968570836", "应收 65099.78 元", "尾号 3608 和 8683", "报告 3058-6863", "单价 0.683 元"]
var second: NSWindow?
func page(_ k: Int) {
    second?.orderOut(nil); second = nil; let v = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 560)); w.title = "第 \(k + 1) 张"
    func list() { for i in 0..<16 { label(v, "第 \(i + 1) 项  物料 \(["螺栓", "垫圈", "轴承", "皮带"][i % 4]) 批次 A\(300 + i * 7)", 30, 520 - CGFloat(i) * 32, 330); label(v, "库位 \(i * 3 + 11) 号架，数量 \(120 + i * 13)", 400, 520 - CGFloat(i) * 32, 300) } }
    switch k {
    // 名称是真的文字，数值是画的。
    case 0: for (i, q) in [("设备编号", "QX-7741"), ("保养日期", "2027-02-14"), ("运行小时", "18,306")].enumerated() { label(v, q.0, 60, 480 - CGFloat(i) * 50, 120); let d = q.1; v.addSubview(D(NSRect(x: 220, y: 476 - CGFloat(i) * 50, width: 300, height: 30)) { _ in put(d, 4, 6) }) }
    // 一张大图盖住了列表，辅助功能还在说列表。
    case 1: list(); v.addSubview(D(NSRect(x: 150, y: 90, width: 460, height: 380)) { b in fill(b); for (i, t) in ["收货单位：青禾书店", "箱数：37 箱，破损 2 箱", "实付运费 415 元，欠 85 元", "到货时间 12 月 9 日 16:20"].enumerated() { put(t, 40, 60 + CGFloat(i) * 42) } })
    // 图片的说明是名字，价钱画在图里。
    case 2: for (i, q) in [("竹编灯罩", "¥268 限时"), ("陶土花盆", "¥59 包邮"), ("铜制书挡", "¥415 预售")].enumerated() { let x = 20 + CGFloat(i) * 245, m = NSImage(size: NSSize(width: 220, height: 180), flipped: true) { b in fill(b, .systemYellow); put(q.1, 60, 130, 20); return true }, iv = NSImageView(frame: NSRect(x: x, y: 300, width: 220, height: 180)); iv.image = m; iv.setAccessibilityLabel(q.0); v.addSubview(iv); label(v, q.0, x + 60, 274, 120) }
    // 盖在上面的另一个窗口。
    case 3: list(); let p = W(contentRect: NSRect(x: w.frame.minX + 100, y: w.frame.minY + 40, width: 560, height: 440), styleMask: [.titled], backing: .buffered, defer: false); p.isReleasedWhenClosed = false; p.title = "回单"; p.contentView!.addSubview(D(p.contentView!.bounds) { b in fill(b); for (i, t) in ["安和冷运 含税 9120 元", "电话里先报的是 8650 元", "Contact: Wen Ji  15800003317"].enumerated() { put(t, 40, 60 + CGFloat(i) * 42) } }); p.order(.above, relativeTo: w.windowNumber); second = p
    // 歪着的表，有空格子。
    case 4: v.addSubview(D(v.bounds) { b in fill(b); let c = NSGraphicsContext.current!.cgContext; c.translateBy(x: 0, y: 26); c.rotate(by: -0.03); for (i, r) in [["姓名", "交通", "住宿", "合计"], ["林素", "1,360", "3,500", "4,860"], ["高远", "", "1,275", "1,275"], ["赵一鸣", "9,310", "", "9,310"]].enumerated() { for (j, t) in r.enumerated() { put(t, 60 + CGFloat(j) * 160, 60 + CGFloat(i) * 30, 13) } } })
    // 小字。
    case 5: v.addSubview(D(v.bounds) { b in fill(b, NSColor(white: 0.96, alpha: 1)); put("第十二条　逾期每日按应付金额的 0.05% 支付违约金。合同编号 4417-0926-KX。", 50, 60, 9); put("Section 7.3  Notice is deemed received on the third business day after posting.", 50, 80, 9) })
    // 转了几手的照片：先画成很小的图再放大。认错的数要带 (?)。
    case 6: let k = 0.6, c = CGContext(data: nil, width: Int(760 * k), height: Int(560 * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: 560 * k); c.scaleBy(x: k, y: -k); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true); fill(NSRect(x: 0, y: 0, width: 760, height: 560)); for (i, t) in worn.enumerated() { put(t, 50, 40 + CGFloat(i) * 40, 12) }; NSGraphicsContext.restoreGraphicsState()
        let j = NSImage(data: NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.35])!)!
        v.addSubview(D(v.bounds) { b in NSGraphicsContext.current!.imageInterpolation = .high; j.draw(in: b, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil) })
    // 画出来的密码框、画出来的真人验证：都不许留。
    case 7: v.addSubview(D(v.bounds) { b in fill(b); put("云仓后台", 300, 60, 26); put("工号", 200, 160); put("K20931", 280, 160); put("密码", 200, 210); put("••••••••", 280, 210); put("登录", 365, 268) })
    default: v.addSubview(D(v.bounds) { b in fill(b); put("订单 88213 的收件人是纪文清", 60, 40); put("请拖动滑块完成拼图", 260, 120, 16) }) }
    w.contentView = v
}
var now = 0; page(0); w.isReleasedWhenClosed = false; w.orderBack(nil); app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w])
let dive = Int64(A.count > 2 ? A[2] : "") ?? -1
NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { e in
    guard e.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == dive else { exit(3) }
    if e.type == .keyDown, e.keyCode == 124 { now += 1; page(now) }; return nil
}
Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() { exit(4) } }
DispatchQueue.main.asyncAfter(deadline: .now() + (A.count > 1 ? Double(A[1])! : 60)) { exit(0) }
app.run()
