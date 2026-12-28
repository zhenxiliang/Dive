import AppKit
import ApplicationServices

@_silgen_name("_AXUIElementGetWindow") private func _AXUIElementGetWindow(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

struct Elem {
    let id: Int
    let ref: AXUIElement
    let role: String
    let name: String
    let value: String
    let frame: CGRect
    let enabled: Bool
    let focused: Bool
    let secure: Bool
    /// Chosen by the person or for them: a selected row, a ticked box.
    var picked = false
}

struct Snapshot {
    var pid: pid_t = 0
    var app = ""
    var title = ""
    var window: AXUIElement?
    var windowID: CGWindowID = 0
    var frame: CGRect = .zero
    var elems: [Elem] = []
    var lines: [String] = []
    var truncated = false
    var hasSecure = false
    var pages: [Veil.Page] = []
    /// A large picture inside the page, such as a game or a video, that the window shows only part of.
    var cut: Cut?
    struct Cut { var shown = 0.0, steps = 0, below = true, tall = false }
    /// How many pages were left out because the window does not show them.
    var buried = 0
    var ms = 0.0
    /// Changes whenever the visible text or state changes.
    var signature: Int { var h = Hasher(); h.combine(title); for l in lines { h.combine(l.replacingOccurrences(of: " [焦点]", with: "")) }; return h.finalize() }
}

enum AX {
    static func attr(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
    }
    static func str(_ e: AXUIElement, _ k: String) -> String { (attr(e, k) as? String) ?? "" }
    static func bool(_ e: AXUIElement, _ k: String) -> Bool { (attr(e, k) as? Bool) ?? false }
    static func elem(_ e: AXUIElement, _ k: String) -> AXUIElement? {
        guard let v = attr(e, k), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    /// The list something stands in, or the thing itself when it is one.
    static func list(around e: AXUIElement) -> AXUIElement? {
        var at = e
        for _ in 0..<8 {
            if ["AXOutline", "AXTable", "AXList", "AXGrid", "AXCollection", "AXBrowser"].contains(str(at, kAXRoleAttribute)) || !elems(at, kAXSelectedRowsAttribute).isEmpty { return at }
            guard let up = elem(at, kAXParentAttribute), !["AXWindow", "AXWebArea", "AXApplication"].contains(str(up, kAXRoleAttribute)) else { return nil }
            at = up
        }
        return nil
    }
    static func chosen(_ l: AXUIElement) -> [AXUIElement] { for k in [kAXSelectedRowsAttribute, kAXSelectedChildrenAttribute] { let c = elems(l, k); if !c.isEmpty { return c } }; return [] }
    static func elems(_ e: AXUIElement, _ k: String) -> [AXUIElement] { (attr(e, k) as? [AXUIElement]) ?? [] }
    static func settable(_ e: AXUIElement, _ k: String) -> Bool {
        var b: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(e, k as CFString, &b) == .success && b.boolValue
    }
    static func actions(_ e: AXUIElement) -> [String] {
        var a: CFArray?
        return AXUIElementCopyActionNames(e, &a) == .success ? (a as? [String]) ?? [] : []
    }
    static func rect(_ e: AXUIElement) -> CGRect {
        guard let p = attr(e, kAXPositionAttribute), let s = attr(e, kAXSizeAttribute) else { return .zero }
        return rect(p, s)
    }
    private static func rect(_ p: CFTypeRef?, _ s: CFTypeRef?) -> CGRect {
        guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return .zero }
        var o = CGPoint.zero, z = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &o), AXValueGetValue(s as! AXValue, .cgSize, &z) else { return .zero }
        return CGRect(origin: o, size: z)
    }
    static func windowID(_ w: AXUIElement) -> CGWindowID { var id: CGWindowID = 0; return _AXUIElementGetWindow(w, &id) == .success ? id : 0 }

    static func app(_ pid: pid_t) -> AXUIElement {
        let a = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a, 0.6)
        return a
    }

    private static var woken = Set<pid_t>()
    private static let wakeLock = NSLock()
    /// Chromium and Electron only build their web tree once an assistive client asks for it.
    static func wake(_ pid: pid_t) -> Bool {
        wakeLock.lock(); defer { wakeLock.unlock() }
        guard woken.insert(pid).inserted else { return false }
        let a = app(pid)
        let r1 = AXUIElementSetAttributeValue(a, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if r1 != .success { AXUIElementSetAttributeValue(a, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
        return true
    }

    static func mainWindow(_ pid: pid_t) -> AXUIElement? {
        let a = app(pid), usable = [kAXFocusedWindowAttribute, kAXMainWindowAttribute].compactMap { elem(a, $0) }.filter { str($0, kAXRoleAttribute) == kAXWindowRole && !bool($0, kAXMinimizedAttribute) && rect($0).width > 60 }
        // A panel over the main window is looked at together with it, as a sheet or a popover is, also while it has the keyboard. One that holds up the app is looked at alone.
        if usable.count == 2, !CFEqual(usable[0], usable[1]), !bool(usable[0], kAXModalAttribute), LiveView.together(rect(usable[0]), rect(usable[1])), Ensemble.set(pid, windowID(usable[1]), alone: true).panes.contains(where: { $0.id == windowID(usable[0]) }) { return usable[1] }
        if let w = usable.first { return w }
        // Finder reports the desktop itself as a window-like scroll area.
        let ws = elems(a, kAXWindowsAttribute).filter { str($0, kAXRoleAttribute) == kAXWindowRole }
        return ws.filter { !bool($0, kAXMinimizedAttribute) && rect($0).width > 60 }
            .max { rect($0).width * rect($0).height < rect($1).width * rect($1).height } ?? ws.first
    }

    /// The window that has the app's keyboard, be it a sheet, a popover or a panel: the one the focused control is in.
    static func ears(_ pid: pid_t) -> CGWindowID {
        // What lives in another process says nothing of use about the windows of this one.
        let a = app(pid), w = elem(a, kAXFocusedUIElementAttribute).flatMap { maker($0) ?? pid == pid ? windowID($0) : nil } ?? 0
        return w != 0 ? w : elem(a, kAXFocusedWindowAttribute).map(windowID) ?? 0
    }
    private typealias Real = @convention(c) (AXUIElement, UnsafeMutablePointer<pid_t>) -> AXError
    private static let real = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetActualPid").map { unsafeBitCast($0, to: Real.self) }
    /// The process that hears the keys. The system draws the insides of some panels and popovers for the app in a process of its own, with a window of its
    /// own that is never shown, and keys that go to the app instead are lost. A web page has a process too, but no window: its keys go through the app.
    static func hearer(_ pid: pid_t) -> pid_t {
        // Before the app says which control has the focus, what fills the window with the keyboard tells.
        let a = app(pid), f = elem(a, kAXFocusedUIElementAttribute) ?? elem(a, kAXFocusedWindowAttribute).flatMap { elems($0, kAXChildrenAttribute).first }
        guard let q = f.flatMap(maker), q != pid, !Ensemble.windows(of: q).isEmpty else { return pid }
        return q
    }
    /// The process a thing really lives in, whichever app shows it.
    static func maker(_ e: AXUIElement) -> pid_t? { var p: pid_t = 0; return real?(e, &p) == .success && p > 0 ? p : nil }
    private static let keys: [String] = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
        kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXFocusedAttribute, kAXChildrenAttribute,
        kAXPlaceholderValueAttribute, kAXHelpAttribute, kAXSelectedAttribute, "AXVisibleRows", "AXVisibleChildren", kAXExpandedAttribute,
    ]
    private static let interactive: [String: String] = [
        "AXButton": "button", "AXTextField": "field", "AXTextArea": "textarea", "AXSearchField": "search",
        "AXCheckBox": "checkbox", "AXRadioButton": "radio", "AXPopUpButton": "popup", "AXMenuButton": "menubutton",
        "AXComboBox": "combo", "AXLink": "link", "AXSlider": "slider", "AXTab": "tab", "AXMenuItem": "menuitem",
        "AXMenuBarItem": "menubar", "AXDisclosureTriangle": "disclosure", "AXIncrementor": "stepper", "AXColorWell": "color",
        "AXSwitch": "switch", "AXDockItem": "dock",
    ]

    private static let titlebar = ["AXCloseButton": "关闭窗口", "AXMinimizeButton": "最小化", "AXZoomButton": "缩放窗口", "AXFullScreenButton": "全屏"]

    private struct Node { let e: AXUIElement; let depth: Int; let inRow: Bool; var path: [Spot] = [], inPage = false, inBar = false, area = -1, home = CGRect.zero }
    /// Whether tabs and toolbars are written in one line, and whether plain words in a list entry carry their position. Tests compare both ways.
    nonisolated(unsafe) static var tight = true, spots = true
    /// Which child of which container something came from.
    struct Spot { let list: Int, nth: Int }
    /// A container that may turn out to be a list of cards: what each child showed, and where.
    struct Shelf { let total: Int; var frames: [Int: CGRect] = [:]; var lines: [Int: [Int]] = [:]; var up: [Int] = [] }
    static func gather(tabs: [(id: Int, name: String, on: Bool)]) -> String {
        var order: [String] = [], first: [String: Int] = [:], count: [String: Int] = [:]
        for t in tabs where !t.on { let k = t.name.clipped(16); if count[k] == nil { order.append(k); first[k] = t.id }; count[k, default: 0] += 1 }
        let now = tabs.first { $0.on }.map { "当前 #\($0.id) \($0.name.clipped(24))" } ?? ""
        let shown = order.suffix(30), rest = order.count - shown.count
        return "[标签页] 共 \(tabs.count) 个，click #编号 切换：" + ([now].filter { !$0.isEmpty } + shown.map { "#\(first[$0]!) \($0)\(count[$0]! > 1 ? "（同名 \(count[$0]!) 个）" : "")" }).joined(separator: "｜") + (rest > 0 ? "｜另有 \(rest) 个没列，写 click \"标题\" 也能切" : "")
    }
    /// The tab now showing in a window with tabs.
    static func currentTab(_ win: AXUIElement) -> AXUIElement? {
        var q = [win], i = 0
        while i < q.count, i < 1200 {
            let e = q[i]; i += 1
            let r = str(e, kAXRoleAttribute)
            if ["AXWebArea", "AXButton", "AXTextField", "AXToolbar", "AXMenuButton", "AXStaticText"].contains(r) { continue }
            if r == "AXRadioButton", str(e, kAXSubroleAttribute) == "AXTabButton" { if (attr(e, kAXValueAttribute) as? NSNumber)?.intValue == 1 { return e }; continue }
            q += elems(e, kAXChildrenAttribute)
        }
        return nil
    }
    /// True when the tab was not showing and now is.
    static func press(tab: AXUIElement, in win: AXUIElement) -> Bool {
        if let now = currentTab(win), CFEqual(now, tab) { return false }
        return AXUIElementPerformAction(tab, kAXPressAction as CFString) == .success
    }
    /// The words of a listing without numbers and positions, one entry to a line.
    static func entries(_ lines: [String]) -> [String] {
        var out: [String] = [], cur: [String] = [], inside = false
        func close() {
            // "Totoro" next to "Totoro / となりのトトロ" says nothing more.
            let k = cur.enumerated().filter { i, t in !cur.enumerated().contains { j, u in j != i && u.count > t.count && t.count >= 2 && u.hasPrefix(t) } }.map(\.element)
            if !k.isEmpty { out.append(k.joined(separator: "｜")) }; cur = []
        }
        for l in lines {
            if l.hasPrefix("──") { close(); inside = !l.contains("到此"); continue }
            guard let a = l.firstIndex(of: "\""), let b = l.lastIndex(of: "\""), a < b else { continue }
            let t = String(l[l.index(after: a)..<b]).replacingOccurrences(of: "\" = \"", with: "：")
            if !t.isEmpty, cur.last != t { cur.append(t) }
            if !inside { if out.last?.hasPrefix(t) == true { cur = [] } else { close() } }
        }
        close()
        return out
    }
    /// What was really on screen for something just written down, found by the words the two share.
    static func proof(_ note: String, _ entries: [String]) -> [String] {
        let n = note.folded
        let hits = entries.compactMap { e -> (String, Int)? in
            let c = e.components(separatedBy: "｜").flatMap { $0.components(separatedBy: "/") }.map { $0.trimmingCharacters(in: .whitespaces).folded }.filter { $0.count >= 2 && n.contains($0) }
            // A score alone is shared by half the list; it takes a name.
            guard let m = c.filter({ $0.contains { !$0.isNumber && !$0.isPunctuation } }).map(\.count).max() else { return nil }
            return (e, m)
        }
        // A whole entry says more than a stray word in the page's menu.
        let full = hits.filter { $0.0.contains("｜") }
        if full.isEmpty {
            // No list here: a page about one thing. Take every line the note could have come from.
            guard hits.contains(where: { $0.1 >= 4 }) else { return [] }
            let want = Set(figures(note)), names = Set(hits.map(\.0)); var seen = Set<String>()
            let lines = entries.enumerated().filter { i, e in names.contains(e) || !want.isDisjoint(with: figures(e)) || i > 0 && e.count <= 12 && !want.isDisjoint(with: figures(entries[i - 1])) }.map(\.element).filter { seen.insert($0).inserted }
            return [lines.prefix(16).map { $0.clipped(40) }.joined(separator: "；")]
        }
        let pool = full
        guard let top = pool.map(\.1).max() else { return [] }
        return pool.filter { $0.1 * 2 >= top }.prefix(5).map { $0.0.clipped(150) }
    }
    static func figures(_ s: String) -> [String] {
        var out: [String] = [], cur = ""
        for c in s + " " { if c.isASCII && c.isNumber || c == "." && !cur.isEmpty { cur.append(c) } else if !(c == "," && !cur.isEmpty) { while cur.hasSuffix(".") { cur.removeLast() }; if !cur.isEmpty { out.append(cur) }; cur = "" } }
        return out
    }
    /// Figures in a note that the list entry it was taken from does not contain: the usual sign of having read the line above or below.
    /// Said only of whole entries. On a page about one thing the facts are spread over many lines, and some figures are worked out.
    static func strays(_ note: String, _ shown: [String]) -> [String] {
        guard !shown.isEmpty, shown.allSatisfy({ $0.contains("｜") }) else { return [] }
        let has = Set(figures(shown.joined(separator: " ")))
        var seen = Set<String>()
        return figures(note).filter { !has.contains($0) && seen.insert($0).inserted }
    }
    /// Mark where one entry ends and the next begins. A flat run of text gives no hint that "28" belongs to what follows it, not to what came before.
    /// Some pages hand over the pieces of all cards in one flat run. Reading along a card goes down; starting the next one jumps back up, or back to the left.
    static func regroup(_ s: Shelf) -> Shelf? {
        let kids = s.lines.keys.sorted().filter { !(s.lines[$0] ?? []).isEmpty }
        guard kids.count >= 6, kids.allSatisfy({ s.frames[$0] != nil }) else { return nil }
        var groups: [[Int]] = [], prev = CGRect.null
        for k in kids {
            let f = s.frames[k]!
            if prev.isNull || f.minY < prev.minY - 12 || f.maxX < prev.minX { groups.append([k]) } else { groups[groups.count - 1].append(k) }
            prev = f
        }
        guard groups.count >= 3 else { return nil }
        let sizes = groups.map(\.count).sorted(), usual = sizes[sizes.count / 2]
        guard usual >= 2, sizes.filter({ abs($0 - usual) <= 1 }).count * 10 >= sizes.count * 7 else { return nil }
        var out = Shelf(total: groups.count, up: s.up)
        for (i, g) in groups.enumerated() {
            out.lines[i] = g.flatMap { s.lines[$0]! }
            // Widths differ from piece to piece; the card is as wide as its place in the row.
            let u = g.reduce(CGRect.null) { $0.union(s.frames[$1]!) }; out.frames[i] = CGRect(x: u.midX - 100, y: u.minY, width: 200, height: u.height)
        }
        return out
    }
    static func divide(_ lines: [String], _ all: [Shelf], screen: CGRect) -> [String] {
        var shelves = all
        for s in all { if let g = regroup(s) { shelves.append(g) } }
        let good = shelves.map { s -> Bool in
            let shown = s.lines.filter { !$0.value.isEmpty }
            guard s.total >= 3, shown.count >= 2, shown.filter({ $0.value.count >= 2 }).count * 10 >= shown.count * 7 else { return false }
            let f = shown.keys.compactMap { s.frames[$0] }.filter { $0.width > 60 && $0.height > 24 }
            guard f.count * 10 >= shown.count * 8, f.count >= 2 else { return false }
            let w = f.map(\.width).sorted()[f.count / 2], h = f.map(\.height).sorted()
            return f.filter { abs($0.width - w) <= 6 }.count * 10 >= f.count * 8 && h.last! <= h.first! * 3
        }
        // Rows of cards: the cards are the entries, not the rows.
        var inner = [Set<Int>](repeating: [], count: shelves.count)
        for (i, s) in shelves.enumerated() where good[i] {
            let mine = Set(s.lines.values.flatMap { $0 })
            for u in s.up { for (k, l) in shelves[u].lines where !mine.isDisjoint(with: l) { inner[u].insert(k) } }
        }
        let use = shelves.indices.filter { good[$0] && inner[$0].count * 10 < shelves[$0].lines.count * 6 }, picked = Set(use)
        var before: [Int: String] = [:]
        for i in use where picked.isDisjoint(with: shelves[i].up) {
            for (k, l) in shelves[i].lines {
                guard let a = l.min() else { continue }
                let cut = shelves[i].frames[k].map { $0.maxY > screen.maxY + 8 || $0.minY < screen.minY - 8 } ?? false
                before[a] = "──" + (cut ? "（这一条没露全，缺的要滚动才看得到）" : "")
            }
            if let z = shelves[i].lines.values.compactMap({ $0.max() }).max(), z + 1 < lines.count, before[z + 1] == nil {
                // What is in view is rarely all there is, and a list that seems to end sends the reader off to another page.
                let n = shelves[i].lines.values.filter { !$0.isEmpty }.count, all = shelves[i].total
                before[z + 1] = "── 画面里的列表到此" + (all >= n + 2 ? "。只露出 \(n) 条，这一页的列表共有约 \(all) 条：其余的往下滚，或用 read 1 一次读完整页" : "")
            }
        }
        guard !before.isEmpty else { return lines }
        return lines.enumerated().flatMap { i, l in before[i].map { [$0, l] } ?? [l] }
    }

    /// Bounded, visibility-pruned walk of one window. `crop` maps coordinates into the 0–1000 space of the screenshot.
    static func snapshot(pid: pid_t, preferred: AXUIElement? = nil, crop: CGRect? = nil, limit: Int = 170, budgetMs: Double = 450, whole: Bool = false) -> Snapshot {
        let t0 = nowMs(), hidden = Veil.hidden(pid)
        var s = Snapshot()
        s.pid = pid
        s.app = NSRunningApplication(processIdentifier: pid)?.localizedName ?? ""
        let root = app(pid)
        guard let win = preferred ?? mainWindow(pid) else { s.ms = nowMs() - t0; return s }
        s.window = win
        s.windowID = windowID(win)
        s.frame = rect(win)
        s.title = str(win, kAXTitleAttribute)
        let space = crop ?? s.frame

        var stack: [Node] = [Node(e: whole ? page(win)?.area ?? win : win, depth: whole ? 1 : 0, inRow: false, home: s.frame)]
        // Open menus and whatever the app has put on the window belong to the same moment on screen. What lies in front is told first:
        // it is what has just come up, and a long window behind it must not crowd it out.
        var upon: [AXUIElement] = []
        for c in elems(root, kAXChildrenAttribute).reversed() where !whole && str(c, kAXRoleAttribute) == "AXMenu" { upon.append(c) }
        let windows = whole ? [] : elems(root, kAXWindowsAttribute), panes = whole ? [] : Ensemble.set(pid, s.windowID).panes
        for w in windows where !CFEqual(w, win) {
            // In full screen, browsers keep the toolbar in a separate window above the page.
            let bar = space.width > s.frame.width - 2 && space.height > s.frame.height + 20 && space.contains(CGPoint(x: rect(w).midX, y: rect(w).midY)) && rect(w).height < 180
            if bar || bool(w, kAXModalAttribute) { upon.append(w) }
        }
        for p in panes.reversed() where p.id != s.windowID { if let r = Ensemble.root(p, panes, windows, root), !upon.contains(where: { CFEqual($0, r) }), !CFEqual(r, win) { upon.append(r) } }
        stack += upon.map { Node(e: $0, depth: 0, inRow: false, home: rect($0)) }
        var visited = 0, areas: [Veil.Page] = [], parts: [pid_t: CGRect] = [:]
        var texts = Set<String>(), shelves: [Shelf] = [], pageLines = 0, tabs: [(at: Int, id: Int, name: String, on: Bool)] = [], bar: [(at: Int, id: Int, name: String, off: Bool)] = []
        var near: (String, CGRect) = ("", .zero)
        func at(_ f: CGRect) -> String {
            guard f.width > 0 && space.width > 0 else { return "" }
            let x = Int(((f.midX - space.minX) / space.width * 1000).rounded()), y = Int(((f.midY - space.minY) / space.height * 1000).rounded())
            guard (0...1000).contains(x) && (0...1000).contains(y) else { return "" }
            return " @" + Parser.space.encode((f.midX - space.minX) / space.width, (f.midY - space.minY) / space.height, LiveView.outSize(space))
        }
        while let n = stack.popLast() {
            visited += 1
            if visited > (whole ? 12_000 : 2600) || nowMs() - t0 > budgetMs || s.lines.count >= limit + (tight ? 140 : 0) { s.truncated = true; break }
            // A long page must not push the tabs and buttons around it out of the list.
            if tight, n.inPage, pageLines >= limit { s.truncated = true; continue }
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(n.e, keys as CFArray, AXCopyMultipleAttributeOptions(), &raw) == .success,
                  let v = raw as? [AnyObject], v.count == keys.count else { continue }
            func S(_ i: Int) -> String { (v[i] as? String) ?? "" }
            let role = S(0), sub = S(1)
            // Already told, on its own.
            if n.depth > 0, ["AXPopover", "AXSheet", "AXMenu"].contains(role), upon.contains(where: { CFEqual($0, n.e) }) { continue }
            let f = rect(v[5], v[6])
            if !whole, f.width > 0, let q = maker(n.e), q != pid { parts[q] = parts[q]?.union(f) ?? f }
            let isMenu = role.hasPrefix("AXMenu"), home = ["AXPopover", "AXSheet", "AXMenu"].contains(role) ? f : n.home
            // Scrolled out of the window it is in.
            if !whole && n.depth > 0 && !isMenu && f.width > 0 && f.height > 0 && !f.intersects(home.insetBy(dx: -4, dy: -4)) { continue }
            var area = n.area
            if role == "AXWebArea" { if hidden.contains(where: { CFEqual($0, n.e) }) { continue }; area = areas.count; areas.append(Veil.Page(e: n.e, frame: f)) }
            if s.cut == nil, let page = areas.first?.frame, n.inPage || areas.count > 1, ["AXWebArea", "AXCanvas", "AXImage", "AXVideo"].contains(role) || sub == "AXVideo" {
                // A photograph is only a photograph; a canvas, which browsers also call an image, has no address of its own.
                let c = cutOff(f, by: page.intersection(s.frame)); if c != nil, role != "AXImage" || attr(n.e, "AXURL") == nil { s.cut = c }
            }
            if let p = n.path.last { shelves[p.list].frames[p.nth] = f }
            let had = s.lines.count
            let secure = role == "AXSecureTextField" || sub == "AXSecureTextField"
            if secure { s.hasSecure = true; if area >= 0 { areas[area].secure = true } }
            var name = S(2)
            if name.isEmpty { name = S(3) }
            var value = secure ? "" : ((v[4] as? String) ?? (v[4] as? NSNumber).map { $0.stringValue } ?? "")
            let enabled = (v[7] as? Bool) ?? true
            let focused = (v[8] as? Bool) ?? false
            let selected = (v[12] as? Bool) ?? false
            let kids: [AXUIElement] = {
                for i in whole ? [] : [13, 14] { if let a = v[i] as? [AXUIElement], !a.isEmpty { return a } }
                return (v[9] as? [AXUIElement]) ?? []
            }()

            if area >= 0, !secure, areas[area].words.count < 14, f.width > 6, f.height > 6, s.frame.contains(CGPoint(x: f.midX, y: f.midY)), kids.count <= 2 || role == "AXHeading" {
                let w = (role == "AXStaticText" && !value.isEmpty ? value : name).folded
                if (2...24).contains(w.count), !areas[area].words.contains(where: { $0.s == w }) { areas[area].words.append((w, f)) }
            }
            var kind = interactive[role]
            if sub == "AXSearchField" { kind = "search" }
            if sub == "AXSwitch" || sub == "AXToggle" { kind = "switch" }
            if role == "AXRadioButton" && sub == "AXTabButton" { kind = "tab" }
            let isRow = role == "AXRow" || role == "AXOutlineRow" || (role == "AXCell" && !n.inRow)
            var descend = true
            if kind == nil && isRow && f.height > 0 { kind = "row" }
            if kind == nil && ["AXImage", "AXGroup", "AXStaticText"].contains(role) && !name.isEmpty && kids.count <= 3 && actions(n.e).contains(kAXPressAction) { kind = "item" }

            if role == "AXDateTimeArea", case let l = Moment.parts(n.e), !l.isEmpty { kind = "time"; descend = false; value = Moment.read(l); if value.isEmpty { value = "没填，写成 \(Moment.form(l))" } }

            if let kind, f.width >= 3, f.height >= 3 || isMenu {
                if name.isEmpty { name = S(10) }
                if name.isEmpty || sub.hasPrefix("AXFullScreen") { name = titlebar[sub] ?? S(11) }
                if name.isEmpty || kind == "row" {
                    let t = gather(kids, 3)
                    if !t.isEmpty { name = name.isEmpty ? t : name + " " + t }
                }
                if ["button", "link", "menuitem", "tab", "row", "item", "radio", "checkbox"].contains(kind) {
                    // Row children that are themselves controls still matter; plain labels do not.
                    descend = kind == "row" || isMenu
                }
                let id = s.elems.count + 1
                s.elems.append(Elem(id: id, ref: n.e, role: kind, name: name.oneLine, value: value, frame: f, enabled: enabled, focused: focused, secure: secure, picked: selected || kind == "checkbox" && value == "1"))
                var line = "#\(id) \(kind)"
                if !name.isEmpty { line += " \"\(name.oneLine.ends(whole ? 200 : kind == "row" ? 90 : 60))\"" }
                // "View", "Edit" and the like repeat on every row; the text beside them tells them apart.
                if ["button", "link", "checkbox"].contains(kind) && name.count <= 6 && !near.0.isEmpty && abs(near.1.midY - f.midY) < 14 && near.1.midX < f.midX { line += "（\(near.0.clipped(30))）" }
                if secure { line += " (密码框，禁止操作)" }
                if ["field", "textarea", "search", "combo", "popup", "slider", "time"].contains(kind) && !value.isEmpty { line += " = \"\(value.oneLine.clipped(120))\"" }
                if ["checkbox", "switch", "radio", "tab"].contains(kind) && (value == "1" || selected) { line += " [开]" }
                else if selected { line += " [选中]" }
                if let ex = v[15] as? Bool, ex { line += " [已展开]" }
                if !enabled { line += " [禁用]" }
                if focused { line += " [焦点]" }
                line += at(f)
                if tight, !whole, !focused, !name.isEmpty, !n.inPage {
                    if kind == "tab" { tabs.append((s.lines.count, id, name.oneLine, value == "1" || selected)) }
                    else if n.inBar && ["button", "menubutton"].contains(kind) || titlebar[sub] != nil { bar.append((s.lines.count, id, name.oneLine, !enabled)) }
                }
                s.lines.append(line)
            } else if role == "AXStaticText" || role == "AXHeading" {
                if value.isEmpty { value = name }
                let t = value.oneLine
                if !t.isEmpty { near = (t, f) }
                if !t.isEmpty && !n.inRow && texts.insert("\(t)|\(Int(f.midX.rounded()))|\(Int(f.midY.rounded()))").inserted { s.lines.append("  \(role == "AXHeading" ? "标题" : "文字") \"\(t.clipped(whole ? 3000 : 110))\"\(!spots && !n.path.isEmpty && n.inPage ? "" : at(f))") }
                descend = role == "AXHeading"
            }
            if s.lines.count > had, n.inPage { pageLines += 1 }
            if s.lines.count > had { for p in n.path { shelves[p.list].lines[p.nth, default: []].append(had) } }
            if descend && n.depth < 60 {
                let inRow = n.inRow || kind == "row", many = kids.count >= 3 && !inRow && !isMenu
                if many { shelves.append(Shelf(total: kids.count, up: n.path.map(\.list))) }
                for (i, k) in kids.enumerated().reversed() { stack.append(Node(e: k, depth: n.depth + 1, inRow: inRow, path: many ? n.path + [Spot(list: shelves.count - 1, nth: i)] : n.path, inPage: n.inPage || role == "AXWebArea", inBar: n.inBar || role == "AXToolbar", area: area, home: home)) }
            }
        }
        if !whole { Ensemble.note(pid, parts) }
        s.pages = areas; s.buried = hidden.count
        // Forty open tabs would cost more words each round than the page itself.
        let gone = "\u{1}"
        if tabs.count > 6 { for t in tabs { s.lines[t.at] = gone } } else { tabs = [] }
        if bar.count > 3 { for b in bar { s.lines[b.at] = gone } } else { bar = [] }
        s.lines = divide(s.lines, shelves, screen: whole ? .infinite : s.frame).filter { $0 != gone }
        if !bar.isEmpty { s.lines.append("[工具栏] " + bar.map { "#\($0.id) \($0.name.clipped(24))\($0.off ? "[禁用]" : "")" }.joined(separator: "｜")) }
        if !tabs.isEmpty { s.lines.append(gather(tabs: tabs.map { ($0.id, $0.name, $0.on) })) }
        s.ms = nowMs() - t0
        return s
    }

    /// Short text of a row or an unnamed control.
    /// Adds a row to the ones chosen in its list, or takes it out again.
    static func also(_ row: AXUIElement) -> Bool {
        var at = row
        for _ in 0..<4 {
            guard let up = elem(at, kAXParentAttribute) else { return false }
            at = up; guard ["AXTable", "AXOutline", "AXList", "AXBrowser"].contains(str(up, kAXRoleAttribute)) else { continue }
            guard settable(up, kAXSelectedRowsAttribute) else { return false }
            let now = elems(up, kAXSelectedRowsAttribute), had = now.contains { CFEqual($0, row) }, want = had ? now.filter { !CFEqual($0, row) } : now + [row]
            guard AXUIElementSetAttributeValue(up, kAXSelectedRowsAttribute as CFString, want as CFArray) == .success else { return false }
            usleep(40_000); return elems(up, kAXSelectedRowsAttribute).count == want.count
        }
        return false
    }
    /// The words inside something, in order, a handful at most.
    static func words(_ e: AXUIElement) -> [String] {
        var out: [String] = [], queue = [(e, 0)], i = 0
        while i < queue.count, i < 80, out.count < 12 {
            let (x, d) = queue[i]; i += 1
            if d > 0, let t = [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].map({ str(x, $0) }).first(where: { !$0.isEmpty }), !out.contains(t) { out.append(t.oneLine) }
            if d < 5 { queue += elems(x, kAXChildrenAttribute).map { ($0, d + 1) } }
        }
        return out
    }
    private static func gather(_ kids: [AXUIElement], _ depth: Int) -> String {
        var out: [String] = []
        for k in kids.prefix(8) {
            let r = str(k, kAXRoleAttribute)
            if r == "AXSecureTextField" { continue }
            if r == "AXStaticText" || r == "AXTextField" || r == "AXImage" || r == "AXButton" {
                var t = r == "AXStaticText" || r == "AXTextField" ? str(k, kAXValueAttribute) : ""
                if t.isEmpty { t = str(k, kAXTitleAttribute) }
                if t.isEmpty { t = str(k, kAXDescriptionAttribute) }
                if !t.isEmpty { out.append(t.oneLine.clipped(50)) }
            } else if depth > 0 {
                let t = gather(elems(k, kAXChildrenAttribute), depth - 1)
                if !t.isEmpty { out.append(t) }
            }
            if out.joined().count > 100 { break }
        }
        return out.joined(separator: " ")
    }

    /// Whether a block that takes up much of the page runs out of the window, and how far to scroll until all of it shows.
    static func cutOff(_ f: CGRect, by view: CGRect) -> Snapshot.Cut? {
        guard view.width > 200, view.height > 200, f.width >= 300, f.height >= 240, f.width * f.height >= view.width * view.height * 0.35, f.width <= view.width * 1.05 else { return nil }
        let seen = f.intersection(view)
        guard !seen.isNull, seen.height > 0 else { return nil }
        let shown = seen.height / f.height
        guard shown < 0.9 else { return nil }
        // Anywhere in this range the whole block is in view; its middle leaves the most room for a coarse step.
        let least = f.maxY - view.maxY, most = f.minY - view.minY, by = f.height > view.height ? most : (least + most) / 2
        return Snapshot.Cut(shown: shown, steps: max(1, Int((abs(by) / 90).rounded())), below: by > 0, tall: f.height > view.height * 1.04)
    }

    /// The page in a browser window, if there is one, and whether it has finished loading.
    /// Of several controls with the same words, the one that shares the smallest surrounding with `hint`.
    static func beside(_ all: [Elem], _ hint: String) -> Elem? {
        let want = hint.folded
        guard !want.isEmpty else { return nil }
        var best: (Elem, Int)?, tie = false
        for el in all.prefix(24) {
            var box = el.ref
            for depth in 1...6 {
                guard let up = elem(box, kAXParentAttribute) else { break }
                box = up
                // Text can be split over several pieces, so compare them joined up.
                var queue = [box], i = 0, words = ""
                while i < queue.count, i < 220 { let e = queue[i]; i += 1; for k in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] { words += str(e, k) }; queue.insert(contentsOf: elems(e, kAXChildrenAttribute), at: i) }
                guard words.folded.contains(want) else { continue }
                if best == nil || depth < best!.1 { best = (el, depth); tie = false } else if depth == best!.1 { tie = true }
                break
            }
        }
        if let best, !tie { return best.0 }
        // Pages often report no rows or cards at all. Then go by reading order and position: the button that belongs to a
        // text is on its line, or else is the next one after it.
        var root = all[0].ref
        for _ in 0..<40 { guard let up = elem(root, kAXParentAttribute), str(up, kAXRoleAttribute) != "AXApplication" else { break }; root = up; if str(root, kAXRoleAttribute) == "AXWebArea" { break } }
        var stack = [root], order: [(hint: CGRect?, el: Elem?)] = [], n = 0
        let t0 = nowMs()
        while let e = stack.popLast(), n < 4000, nowMs() - t0 < 600 {
            n += 1
            if let hit = all.first(where: { CFEqual($0.ref, e) }) { order.append((nil, hit)); continue }
            let kids = elems(e, kAXChildrenAttribute)
            if kids.isEmpty, [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].contains(where: { str(e, $0).folded.contains(want) }) { order.append((rect(e), nil)) }
            stack.append(contentsOf: kids.reversed())
        }
        var picks: [Elem] = []
        for (i, o) in order.enumerated() {
            guard let h = o.hint else { continue }
            let near = [order[..<i].last { $0.el != nil }?.el, order[(i + 1)...].first { $0.el != nil }?.el].compactMap { $0 }
            let level = near.filter { let r = rect($0.ref); return min(r.maxY, h.maxY) - max(r.minY, h.minY) > min(r.height, h.height) * 0.4 }
            if let p = level.count == 1 ? level[0] : order[(i + 1)...].first(where: { $0.el != nil })?.el { picks.append(p) }
        }
        guard let p = picks.first, picks.allSatisfy({ $0.id == p.id }) else { return nil }
        return p
    }
    /// Every way this control names itself right now.
    static func names(_ e: AXUIElement) -> [String] {
        var out = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute].map { str(e, $0) }.filter { !$0.isEmpty }
        // Links and buttons on pages are often named by the text inside them.
        for c in elems(e, kAXChildrenAttribute).prefix(6) { out += [str(c, kAXValueAttribute), str(c, kAXTitleAttribute), str(c, kAXDescriptionAttribute)].filter { !$0.isEmpty }; for d in elems(c, kAXChildrenAttribute).prefix(4) { out += [str(d, kAXValueAttribute), str(d, kAXTitleAttribute)].filter { !$0.isEmpty } } }
        return out
    }
    static func page(_ win: AXUIElement) -> (area: AXUIElement, loaded: Bool)? {
        var queue = [win], i = 0, pid: pid_t = 0; AXUIElementGetPid(win, &pid)
        let gone = Veil.hidden(pid)
        while i < queue.count, i < 700 {
            let e = queue[i]; i += 1
            let role = str(e, kAXRoleAttribute)
            // A hundred open tabs must not hide the page itself.
            if ["AXRadioButton", "AXButton", "AXToolbar", "AXMenuButton", "AXTextField", "AXStaticText", "AXImage"].contains(role) { continue }
            if role == "AXWebArea" {
                if gone.contains(where: { CFEqual($0, e) }) { continue }
                let p = (attr(e, "AXLoadingProgress") as? Double) ?? 1
                return (e, ((attr(e, "AXLoaded") as? Bool) ?? true) && p >= 1)
            }
            queue += elems(e, kAXChildrenAttribute)
        }
        return nil
    }

    /// Finds text anywhere in the window, on screen or not, and scrolls it into view.
    static func reveal(_ win: AXUIElement, _ want: String, budgetMs: Double = 1500) -> String? {
        let ks = [kAXRoleAttribute, kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute, kAXChildrenAttribute] as CFArray
        let w = want.folded, t0 = nowMs()
        var queue = [win], i = 0
        var best: (AXUIElement, String)?
        while i < queue.count, nowMs() - t0 < budgetMs {
            let e = queue[i]; i += 1
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(e, ks, AXCopyMultipleAttributeOptions(), &raw) == .success, let v = raw as? [AnyObject], v.count == 5 else { continue }
            let role = (v[0] as? String) ?? ""
            if !role.hasPrefix("AXMenu") && !["AXWindow", "AXWebArea", "AXTextArea"].contains(role) {
                for k in 1...3 {
                    guard let s = v[k] as? String, s.count < 400 else { continue }
                    let f = s.folded
                    if f == w { best = (e, s); break }
                    if best == nil && f.contains(w) { best = (e, s) }
                }
                if let b = best, b.1.folded == w { break }
            }
            if let c = v[4] as? [AXUIElement] { queue += c }
        }
        guard let b = best else { return nil }
        var e: AXUIElement? = b.0
        for _ in 0..<4 {
            guard let x = e else { break }
            if AXUIElementPerformAction(x, "AXScrollToVisible" as CFString) == .success { return b.1 }
            e = elem(x, kAXParentAttribute)
        }
        return b.1
    }

    /// Where the keys are: the control that has the focus and what it stands in, which is the window with the keyboard or a popover, sharing the keyboard of the
    /// window it hangs on. `main`: that is the app's main window, not something that has come up.
    private static func stand(_ pid: pid_t, _ window: AXUIElement) -> (focus: AXUIElement?, root: AXUIElement, window: AXUIElement, main: Bool) {
        let a = app(pid), w = elem(a, kAXFocusedWindowAttribute) ?? window, f = elem(a, kAXFocusedUIElementAttribute), id = f.flatMap { maker($0) == pid ? windowID($0) : nil } ?? 0
        if let f, id != 0, id != windowID(w), !elems(a, kAXWindowsAttribute).contains(where: { windowID($0) == id }) {
            var at = f; while let up = elem(at, kAXParentAttribute), windowID(up) == id { at = up }
            return (f, at, w, false)
        }
        return (f, w, w, elem(a, kAXMainWindowAttribute).map { CFEqual($0, w) } ?? true)
    }
    private static func writes(_ e: AXUIElement?) -> Bool { e.map { ["AXTextField", "AXTextArea", "AXComboBox"].contains(str($0, kAXRoleAttribute)) } ?? false }
    /// The buttons in something, by every name they go by. `once`: without those whose name comes again, which belong to the entries of a list.
    private static func buttons(_ l: [AXUIElement], pages: Bool = true, once: Bool = false) -> [String] {
        var out: [[String]] = [], left = l, n = 0
        while let e = left.popLast(), n < 500 {
            n += 1; let r = str(e, kAXRoleAttribute)
            if r == kAXButtonRole { if bool(e, kAXEnabledAttribute) { out.append(names(e)) } } else if pages || r != "AXWebArea" { left += elems(e, kAXChildrenAttribute) }
        }
        return (once ? out.filter { b in out.filter { $0.first == b.first }.count == 1 } : out).flatMap { $0 }
    }
    /// What Return would press. `sure`: the button or link with the focus on a page, or the button the window names. Popovers, and some sheets, do not say which of
    /// theirs it is; then it may be any of them. `form`: a line in a form sends the form off, by one of these. `near`: anywhere else on a page only a script knows; these
    /// stand beside the field.
    static func returns(_ pid: pid_t, _ window: AXUIElement) -> (sure: [String], form: [String], near: [String]) {
        let s = stand(pid, window), named = elem(s.window, kAXDefaultButtonAttribute).map(names) ?? []
        var up: [AXUIElement] = [], at = s.focus
        while let e = at, up.count < 40, !["AXWindow", "AXApplication"].contains(str(e, kAXRoleAttribute)) { up.append(e); at = elem(e, kAXParentAttribute) }
        if let page = up.firstIndex(where: { str($0, kAXRoleAttribute) == "AXWebArea" }), let f = up.first, page > 0 {
            if !writes(f) { return (names(f) + named, [], []) }
            let inside = up[1...page]
            if let form = inside.first(where: { str($0, kAXSubroleAttribute) == "AXLandmarkForm" }) { let l = buttons([form]); return str(f, kAXRoleAttribute) == "AXTextArea" ? (named, [], l) : (named, l, []) }
            return (named, [], inside.first { !buttons([$0]).isEmpty }.map { buttons([$0], once: true) } ?? [])
        }
        if !CFEqual(s.root, s.window) { return (buttons([s.root]), [], []) }
        if !named.isEmpty { return (named, [], []) }
        // Nothing in the window itself: then a popover that hangs on it gets the key.
        let own = elems(app(pid), kAXWindowsAttribute), id = windowID(s.window), panes = Ensemble.set(pid, id, alone: true).panes
        return (buttons(panes.filter { p in p.id != id && !own.contains { windowID($0) == p.id } }.compactMap { Ensemble.root($0, panes, own, app(pid)) }.filter { !str($0, kAXRoleAttribute).hasPrefix("AXMenu") } + (s.main ? [] : [s.window])), [], [])
    }
    /// The buttons a shortcut might belong to. No app says which button has which, and its own come before those of the menu. Nothing is in doubt while words are
    /// being written, nor for a command of the menu that text itself carries out, nor where the menu of the main window has the command.
    static func maybe(_ pid: pid_t, _ window: AXUIElement, _ c: Input.Chord, _ item: AXUIElement?) -> [String] {
        let command = c.flags.contains(.maskCommand), letter = c.key.count == 1
        guard command ? letter || ["return", "enter"].contains(c.key) : letter && !c.flags.contains(.maskControl) else { return [] }
        let s = stand(pid, window)
        if writes(s.focus) { if !command { return [] }; if let item, NSTextView.instancesRespond(to: Selector(str(item, kAXIdentifierAttribute))) { return [] } }
        if s.main, item != nil || !command { return [] }
        return buttons([s.root], pages: !s.main)
    }
    /// What lies at a place in the window a click there goes to. What only lies over it, and lets the mouse through, or is another window, is not asked.
    static func thing(_ pid: pid_t, _ p: CGPoint, _ window: CGWindowID) -> AXUIElement? {
        let a = app(pid), to = Input.spot(p, pid: pid, fallback: window).home; var e: AXUIElement?
        guard AXUIElementCopyElementAtPosition(a, Float(p.x), Float(p.y), &e) == .success, let hit = e else { return nil }
        let at = windowID(hit); if to == 0 || at == 0 || at == to || Ensemble.owner(at) != pid { return hit }
        let l = Ensemble.set(pid, window).panes; guard let pane = l.first(where: { $0.id == to }), var x = Ensemble.root(pane, [pane], elems(a, kAXWindowsAttribute), a) else { return nil }
        for _ in 0..<40 { guard let k = elems(x, kAXChildrenAttribute).last(where: { rect($0).contains(p) }) else { break }; x = k }
        return x
    }
    /// What an open menu has to choose from. A mark for those that lead on to another.
    static func offers(_ m: AXUIElement) -> [String] { entries(of: m).map { str($0, kAXTitleAttribute) + (elems($0, kAXChildrenAttribute).isEmpty ? "" : " ▸") }.filter { !$0.isEmpty } }
    static func entries(of m: AXUIElement) -> [AXUIElement] { let l = elems(m, kAXChildrenAttribute); return l.count == 1 && str(l[0], kAXRoleAttribute) == "AXMenu" ? elems(l[0], kAXChildrenAttribute) : l }

    // MARK: menu bar — works while the app stays in the background

    /// Follows a path through the menus: the item it ends at, how much of the path was found, and what is there to choose from at that point.
    static func menu(_ pid: pid_t, _ path: [String]) -> (item: AXUIElement?, known: Int, inside: [String]) {
        guard let bar = elem(app(pid), kAXMenuBarAttribute) else { return (nil, 0, []) }
        func below(_ e: AXUIElement) -> [AXUIElement] { elems(e, kAXChildrenAttribute).flatMap { elems($0, kAXChildrenAttribute) } }
        var level = elems(bar, kAXChildrenAttribute), hit: AXUIElement?, known = 0
        for raw in path {
            let want = raw.folded; guard !want.isEmpty, let h = level.first(where: { str($0, kAXTitleAttribute).folded == want }) ?? level.first(where: { str($0, kAXTitleAttribute).folded.hasPrefix(want) }) else { break }
            hit = h; known += 1; level = below(h)
            // Some are filled in only when they are opened.
            if level.isEmpty, !elems(h, kAXChildrenAttribute).isEmpty { AXUIElementPerformAction(h, kAXPressAction as CFString); usleep(150_000); level = below(h); AXUIElementPerformAction(h, kAXCancelAction as CFString) }
        }
        return (hit, known, level.map { str($0, kAXTitleAttribute) + (elems($0, kAXChildrenAttribute).isEmpty || known == 0 ? "" : " ▸") }.filter { !$0.isEmpty })
    }
    /// Resolves cmd+s style shortcuts to the menu item that owns them.
    static func menuItem(_ pid: pid_t, char: String, mods: CGEventFlags) -> AXUIElement? {
        guard mods.contains(.maskCommand), let bar = elem(app(pid), kAXMenuBarAttribute) else { return nil }
        // AX encodes: 1 shift, 2 option, 4 control, 8 "no command".
        var want = 0
        if mods.contains(.maskShift) { want |= 1 }
        if mods.contains(.maskAlternate) { want |= 2 }
        if mods.contains(.maskControl) { want |= 4 }
        let t0 = nowMs()
        var stack = Array(elems(bar, kAXChildrenAttribute).dropFirst().reversed())
        while let e = stack.popLast(), nowMs() - t0 < 350 {
            if str(e, "AXMenuItemCmdChar").lowercased() == char.lowercased(),
               ((attr(e, "AXMenuItemCmdModifiers") as? NSNumber)?.intValue ?? 0) == want { return e }
            stack.append(contentsOf: elems(e, kAXChildrenAttribute).reversed())
        }
        return nil
    }
}
