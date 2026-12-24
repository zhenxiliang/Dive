// 一个必然会让人打转的小棋盘：左边的卡片每次都能选中，正中那格永远放不下去，也不说为什么；别的格子都能放。
// 放在最底层，不抢焦点。每次点击记到 /tmp/dive-stuck.jsonl。
import AppKit
let out = "/tmp/dive-stuck.jsonl"
final class Board: NSView {
    var picked = false, placed: [Int] = [], t0 = Date()
    let card = NSRect(x: 60, y: 190, width: 130, height: 170), cells = (0..<9).map { NSRect(x: 330 + CGFloat($0 % 3) * 170, y: 60 + CGFloat($0 / 3) * 155, width: 150, height: 135) }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    func text(_ s: String, _ p: NSPoint, _ z: CGFloat, _ c: NSColor = .white) { (s as NSString).draw(at: p, withAttributes: [.font: NSFont.systemFont(ofSize: z, weight: .medium), .foregroundColor: c]) }
    override func draw(_ r: NSRect) {
        NSColor(red: 0.16, green: 0.24, blue: 0.17, alpha: 1).setFill(); bounds.fill()
        (picked ? NSColor.systemYellow : NSColor(white: 0.85, alpha: 1)).setFill(); NSBezierPath(roundedRect: card, xRadius: 12, yRadius: 12).fill()
        NSColor.systemOrange.setFill(); NSBezierPath(ovalIn: NSRect(x: 90, y: 220, width: 70, height: 70)).fill(); text("向日葵", NSPoint(x: 94, y: 315), 20, .black)
        for (i, c) in cells.enumerated() {
            NSColor(red: 0.36, green: 0.6, blue: 0.3, alpha: 1).setFill(); c.fill()
            if placed.contains(i) { NSColor.systemOrange.setFill(); NSBezierPath(ovalIn: NSRect(x: c.midX - 35, y: c.midY - 35, width: 70, height: 70)).fill() }
        }
        text(placed.count >= 3 ? "完成" : "已种下 \(placed.count) / 3", NSPoint(x: 60, y: 60), 30)
    }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil); var what = "空白"
        if card.contains(p) { picked = true; what = "卡片" }
        else if let i = cells.firstIndex(where: { $0.contains(p) }) {
            if i == 4 { what = picked ? "放不下的格子" : "没选就点格子" }
            else if picked, !placed.contains(i) { placed.append(i); picked = false; what = "种下" } else { what = "无效" }
        }
        needsDisplay = true
        let l = "{\"t\": \(Int(Date().timeIntervalSince(t0) * 1000)), \"what\": \"\(what)\", \"n\": \(placed.count)}\n"
        if let h = FileHandle(forWritingAtPath: out) { h.seekToEndOfFile(); h.write(Data(l.utf8)); try? h.close() }
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let f = NSScreen.screens[0].visibleFrame, w = NSWindow(contentRect: NSRect(x: f.minX + 40, y: f.minY + 40, width: 900, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
w.title = "种花"; w.contentView = Board(); w.isReleasedWhenClosed = false; w.orderBack(nil)
app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w])
FileManager.default.createFile(atPath: out, contents: Data())
DispatchQueue.main.asyncAfter(deadline: .now() + 120) { exit(0) }
app.run()
