// 拖动测试用的小窗口：原生滑块、能拖的方块、能调宽的分栏、能排序的列表。状态写进窗口标题。
import AppKit
final class Box: NSView {
    var last = NSPoint.zero; var said: () -> Void = {}
    override func draw(_ r: NSRect) { NSColor.systemOrange.setFill(); bounds.fill() }
    override func mouseDown(with e: NSEvent) { last = e.locationInWindow }
    override func mouseDragged(with e: NSEvent) { let p = e.locationInWindow; frame.origin.x += p.x - last.x; frame.origin.y += p.y - last.y; last = p }
    override func mouseUp(with e: NSEvent) { said() }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { "方块" }
}
final class D: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSplitViewDelegate {
    var w: NSWindow!, s: NSSlider!, b: Box!, sp: NSSplitView!, t: NSTableView!, rows = ["甲", "乙", "丙", "丁"]
    func applicationDidFinishLaunching(_ n: Notification) {
        w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 480), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        let v = w.contentView!
        s = NSSlider(value: 20, minValue: 0, maxValue: 200, target: self, action: #selector(say)); s.frame = NSRect(x: 20, y: 430, width: 400, height: 28); s.setAccessibilityLabel("亮度"); v.addSubview(s)
        b = Box(frame: NSRect(x: 40, y: 330, width: 60, height: 60)); b.said = { [weak self] in self?.say() }; v.addSubview(b)
        sp = NSSplitView(frame: NSRect(x: 20, y: 190, width: 600, height: 110)); sp.isVertical = true; sp.dividerStyle = .thick; sp.delegate = self
        for c in [NSColor.systemTeal, .systemGray] { let x = NSView(frame: NSRect(x: 0, y: 0, width: 295, height: 110)); x.wantsLayer = true; x.layer?.backgroundColor = c.cgColor; sp.addSubview(x) }
        v.addSubview(sp)
        let sc = NSScrollView(frame: NSRect(x: 20, y: 20, width: 300, height: 150)); t = NSTableView(); let c = NSTableColumn(identifier: .init("a")); c.width = 280; t.addTableColumn(c); t.headerView = nil; t.dataSource = self; t.delegate = self; t.rowHeight = 28; t.registerForDraggedTypes([.string]); sc.documentView = t; v.addSubview(sc)
        say(); w.makeKeyAndOrderFront(nil); w.makeMain()
        // 应用不在前台时系统不报主窗口，这里直接报出来，测试就不用抢前台。
        NSApp.setAccessibilityMainWindow(w); NSApp.setAccessibilityWindows([w!])
    }
    @objc func say() { w.title = "拖动实验 s=\(Int(s.doubleValue)) x=\(Int(b.frame.minX)) y=\(Int(b.frame.minY)) d=\(Int(sp.subviews[0].frame.width)) r=\(rows.joined())" }
    func splitViewDidResizeSubviews(_ n: Notification) { if w != nil { say() } }
    func numberOfRows(in _: NSTableView) -> Int { rows.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? { NSTextField(labelWithString: rows[row]) }
    func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { rows[row] as NSString }
    func tableView(_ t: NSTableView, validateDrop i: NSDraggingInfo, proposedRow r: Int, proposedDropOperation o: NSTableView.DropOperation) -> NSDragOperation { t.setDropRow(r, dropOperation: .above); return .move }
    func tableView(_ t: NSTableView, acceptDrop i: NSDraggingInfo, row r: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let x = i.draggingPasteboard.string(forType: .string), let k = rows.firstIndex(of: x) else { return false }
        rows.remove(at: k); rows.insert(x, at: r > k ? r - 1 : r); t.reloadData(); say(); return true
    }
}
let a = NSApplication.shared, d = D(); a.delegate = d; a.setActivationPolicy(.regular); a.run()
