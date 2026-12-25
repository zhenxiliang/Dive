// 假的文件列表：多选几行，点“删除”就从列表里拿掉，什么真文件都不碰。把真正发生的事记到 /tmp/dive-程序名.jsonl：{ev, names}。
// 用法：FileLab [活多少秒] [side：左边多一个侧边栏，里面也有一项是选中的；40 张截图选中 30 张，滚到中间]
import AppKit
let me = (CommandLine.arguments[0] as NSString).lastPathComponent, out = "/tmp/dive-\(me).jsonl"
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
FileManager.default.createFile(atPath: out, contents: Data())
func log(_ d: [String: Any]) { guard let j = try? JSONSerialization.data(withJSONObject: d), let h = FileHandle(forWritingAtPath: out) else { return }; h.seekToEndOfFile(); h.write(j + Data("\n".utf8)); try? h.close() }
final class B: NSButton { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
final class T: NSTableView { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
var files: [(String, String, String)] = [("租房合同 2022.pdf", "2022-03-01", "1.2 MB"), ("租房合同 2023.pdf", "2023-03-02", "1.3 MB"), ("租房合同 2026 最新.pdf", "2026-03-05", "1.4 MB"), ("合同模板.docx", "2025-08-11", "88 KB"), ("发票 11 月.xlsx", "2026-11-30", "45 KB"), ("会议记录.docx", "2026-12-20", "32 KB"), ("旅行照片.jpg", "2026-10-03", "4.1 MB"), ("旅行照片 副本.jpg", "2026-10-03", "4.1 MB")]
final class C: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in t: NSTableView) -> Int { files.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? { let f = files[row], l = NSTextField(labelWithString: c?.identifier.rawValue == "a" ? f.0 : c?.identifier.rawValue == "b" ? f.1 : f.2); l.font = .systemFont(ofSize: 15); return l }
    @objc func erase(_ x: Any?) { let i = table.selectedRowIndexes; guard !i.isEmpty else { log(["ev": "删除", "names": []]); return }; log(["ev": "删除", "names": i.map { files[$0].0 }]); for k in i.reversed() { files.remove(at: k) }; table.reloadData(); table.deselectAll(nil) }
    @objc func fresh(_ x: Any?) { log(["ev": "新建", "names": []]) }
}
let c = C(), s = NSScreen.screens[0].visibleFrame, table = T(), w = NSWindow(contentRect: NSRect(x: s.minX + 60, y: s.minY + 60, width: 820, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
w.title = "我的文件"; w.isReleasedWhenClosed = false
for (id, t, n) in [("a", "名称", 420.0), ("b", "修改日期", 180), ("c", "大小", 120)] { let k = NSTableColumn(identifier: .init(id)); k.title = t; k.width = n; table.addTableColumn(k) }
table.rowHeight = 34; table.allowsMultipleSelection = true; table.dataSource = c; table.delegate = c
let sc = NSScrollView(frame: NSRect(x: 20, y: 70, width: 780, height: 430)); sc.documentView = table; sc.hasVerticalScroller = true; w.contentView!.addSubview(sc)
let del = B(title: "删除", target: c, action: #selector(C.erase)); del.frame = NSRect(x: 700, y: 20, width: 100, height: 34); w.contentView!.addSubview(del)
let new = B(title: "新建", target: c, action: #selector(C.fresh)); new.frame = NSRect(x: 590, y: 20, width: 100, height: 34); w.contentView!.addSubview(new)
final class Side: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let l = ["最近使用", "应用程序", "桌面", "文稿", "下载"]
    func numberOfRows(in t: NSTableView) -> Int { l.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? { let x = NSTextField(labelWithString: l[row]); x.font = .systemFont(ofSize: 15); return x }
}
let side = Side()
if CommandLine.arguments.dropFirst(2).first == "side" {
    files = (1...40).map { ("截图 2026-09-\(String(format: "%02d", $0 % 30 + 1)) 编号\($0).png", "2026-09-\(String(format: "%02d", $0 % 30 + 1))", "\($0 * 7) KB") }
    let t = T(), k = NSTableColumn(identifier: .init("s")), x = NSScrollView(frame: NSRect(x: 20, y: 70, width: 160, height: 430)); k.width = 150; t.addTableColumn(k); t.headerView = nil; t.style = .sourceList; t.rowHeight = 34; t.dataSource = side; t.delegate = side
    x.documentView = t; w.contentView!.addSubview(x); sc.frame = NSRect(x: 190, y: 70, width: 610, height: 430); t.reloadData(); table.reloadData()
    t.selectRowIndexes([2], byExtendingSelection: false); table.selectRowIndexes(IndexSet(0..<30), byExtendingSelection: false); table.scrollRowToVisible(22)
}
w.orderBack(nil); app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w]); w.makeFirstResponder(table); log(["ev": "ready", "names": []])
DispatchQueue.main.asyncAfter(deadline: .now() + (Double(CommandLine.arguments.dropFirst().first ?? "") ?? 300)) { exit(0) }
app.run()
