import AppKit
import CoreImage
import QuartzCore

/// What Dive draws for the person, straight on the screen: above every window, never inside an app, and never in the way of a click.
@MainActor final class Ink {
    enum Kind: Equatable { case over, part, screen }
    /// What the drawing is about. It moves along with it, and is out of sight when that is.
    struct Tie { let pid: pid_t, window: AXUIElement, id: CGWindowID, from: CGRect; var item: AXUIElement?, at = CGRect.zero, url: URL?
        /// Others close by. Parts of a page may move on their own as it loads; what most of them say is what the page has done.
        var more: [(item: AXUIElement, at: CGRect)] = []
        /// The part of the window the page shows itself in: nothing of the drawing is seen outside it.
        var view: AXUIElement? }
    private final class Sheet {
        let kind: Kind, root = CALayer(), under = CALayer(), over = CALayer(), pane: Int
        /// Where its window was when last looked at.
        var window = CGPoint.zero
        /// During which request it was last drawn on.
        var task = 0
        var svg: Svg, figures: [(f: Figure, l: [CALayer], r: CGRect, block: Int)] = []
        /// Where labels were first put, by where they stand now.
        var moved: [(from: CGRect, to: CGRect, block: Int)] = [], tie: Tie?, shift = CGPoint.zero, seen = true
        /// When it was last known to lie right.
        var since = 0.0, puzzled = 0, ticks = 0
        /// Shrinks a drawing that ran off the screen.
        var fit = CGAffineTransform.identity
        init(_ k: Kind, _ s: Svg, pane p: Int) { kind = k; svg = s; pane = p; root.anchorPoint = .zero; root.addSublayer(under); root.addSublayer(over) }
        var box: CGRect { figures.reduce(CGRect.null) { $0.union($1.f.box) } }
    }
    private var sheets: [Sheet] = []
    private var current: Sheet?
    private var panes: [(panel: NSPanel?, board: CALayer, frame: CGRect, scale: CGFloat)] = []
    /// Another request: a drawing made for the last one is not part of the next, unless it is said to be.
    var task = 0
    /// Counts the times a sheet was opened; strokes of one opening belong together.
    private var block = 0
    /// Where the strokes that take the place of older ones go, by name.
    private var slot: (name: String, z: Double)?
    private var top = 0.0
    /// Where parts stood that have just been wiped off, by name: drawn again, they belong at the same depth.
    private var left: [String: (sheet: ObjectIdentifier, z: Double, task: Int)] = [:]
    /// The sheet is to be cleared once something new is there to be seen.
    private var blank = false
    private(set) var made = 0
    private var next = 0.0, watch: Task<Void, Never>?
    /// Whether anything is on show, for the button that wipes it off.
    var changed: (Bool) -> Void = { _ in }
    /// Something new stands on the screen.
    var added: () -> Void = {}
    /// Whether the picture has stayed as it was since then; nil when nobody is looking any more.
    var still: (Double) -> Bool? = { _ in nil }
    var empty: Bool { sheets.allSatisfy { $0.figures.isEmpty } }

    private let real: Bool
    init() {
        real = !Prefs.headless || Self.apart
        rebuild()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            // Places on a screen that is no longer the same mean nothing.
            MainActor.assumeIsolated { self?.wipe(nil); self?.rebuild() }
        }
    }
    #if DEV
    /// Tests only: real panels, behind the wallpaper where nobody sees them.
    static var apart = false
    var windows: [Int] { panes.compactMap { $0.panel?.windowNumber } }
    #else
    private static let apart = false
    #endif
    private func rebuild() {
        panes.forEach { $0.panel?.close() }
        let h = NSScreen.screens.first?.frame.height ?? 0
        panes = NSScreen.screens.map { s in
            let board = CALayer(); board.isGeometryFlipped = true; board.frame = CGRect(origin: .zero, size: s.frame.size)
            let f = CGRect(x: s.frame.minX, y: h - s.frame.maxY, width: s.frame.width, height: s.frame.height)
            guard real else { return (nil, board, f, s.backingScaleFactor) }
            let p = NSPanel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true
            // Above the windows, below Dive's own bar and answers.
            p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1); p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let v = NSView(frame: NSRect(origin: .zero, size: s.frame.size)); // The outermost layer is turned the way its view is, whatever it says itself; so the board lies inside it.
            let host = CALayer(); host.frame = board.frame; v.layer = host; v.wantsLayer = true; host.addSublayer(board)
            p.contentView = v; p.setFrame(s.frame, display: false)
            if Self.apart { p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1) }
            return (p, board, f, s.backingScaleFactor)
        }
    }
    private func pane(_ p: CGPoint) -> Int { panes.firstIndex { $0.frame.contains(p) } ?? 0 }

    // MARK: drawing

    /// A sheet to draw on. The same place again is the same sheet, so a drawing can be added to.
    func open(_ kind: Kind, _ part: [Double]?, crop: CGRect, tie: Tie?, fresh: Bool = false) {
        guard !panes.isEmpty else { return }
        block += 1; slot = nil; blank = false
        let tie = kind == .screen ? nil : tie
        let i = pane(crop.width > 0 ? CGPoint(x: crop.midX, y: crop.midY) : NSEvent.mouseLocation), whole = panes[i].frame
        var r = crop.width > 0 ? crop : whole
        if kind == .screen { r = whole.insetBy(dx: whole.width * 0.08, dy: whole.height * 0.1) }
        if let q = part, q.count == 4 { r = CGRect(x: r.minX + r.width * q[0] / 1000, y: r.minY + r.height * q[1] / 1000, width: r.width * q[2] / 1000, height: r.height * q[3] / 1000) }
        // One that was wiped clean still remembers the page it belonged to.
        for s in sheets where s.figures.isEmpty { s.root.removeFromSuperlayer() }
        sheets.removeAll { $0.figures.isEmpty }; current = nil
        if !fresh, let s = sheets.last(where: { $0.kind == kind && $0.shift == .zero && $0.svg.rect == r && $0.tie?.id == tie?.id }) { current = s; s.svg = Svg(rect: r, flat: kind == .over); blank = kind != .over && s.task != task && !s.figures.isEmpty; s.task = task; return }
        let s = Sheet(kind, Svg(rect: r, flat: kind == .over), pane: i)
        s.tie = tie; s.tie?.url = nil; s.task = task; s.since = taken > 0 ? taken : nowMs()
        if kind != .over { s.under.shadowOpacity = 0.28; s.under.shadowRadius = 9; s.under.shadowOffset = CGSize(width: 0, height: 3) }
        panes[i].board.addSublayer(s.root); sheets.append(s); current = s
    }
    /// Goes on with the last drawing, on the same paper. False when there is no paper: over a picture, places are always those of the newest one.
    func more() -> Bool {
        guard let s = sheets.filter({ !$0.figures.isEmpty }).max(by: { ($0.figures.last?.block ?? 0) < ($1.figures.last?.block ?? 0) }), s.kind != .over else { return false }
        block += 1; slot = nil; blank = false; let v = s.svg.view; s.svg = Svg(rect: s.svg.rect, flat: s.svg.flat); s.svg.view = v; s.task = task; current = s; return true
    }
    /// One element, as written. Says what is wrong with it, if anything.
    func draw(_ tag: String, items: [Elem] = []) -> String? {
        guard let s = current else { return "先写 ```svg 开一块" }
        switch s.svg.take(tag) {
        case .nothing: gone(tag); return nil
        case .bad(let why): return gone(tag) ? nil : why
        case .figure(let f): return draw(f, on: s, items)
        case .figures(let l): for f in l { if let why = draw(f, on: s, items) { return why } }; return nil
        }
    }
    /// A part written again with nothing to be seen in it: that is one way of saying it should go.
    @discardableResult private func gone(_ tag: String) -> Bool {
        guard let t = Svg.read(tag), !t.close, !["g", "svg", "defs", "title", "desc"].contains(t.name), let id = t.a["id"], !id.isEmpty, sheets.contains(where: { $0.figures.contains { $0.block < block && $0.f.names.contains(id) } }) else { return false }
        wipe(id); return true
    }
    private func draw(_ raw: Figure, on s: Sheet, _ items: [Elem]) -> String? {
            var f = pixels(raw, s, items)
            if f.loose, let n = f.names.last {
                guard let old = sheets.reversed().lazy.compactMap({ $0.figures.last { $0.f.names.contains(n) && $0.f.words != nil }?.f }).first, var w = old.words else { return "这句话没写位置，也没有同名的" }
                w.s = f.words!.s; if f.sized { w.size = f.words!.size }; f.words = w; f.fill = f.fill ?? old.fill; f.names = old.names
            }
            if s.kind == .over, f.fill == nil, f.words == nil, !f.tips.0, !f.tips.1 { f = snug(f, items); if f.path?.straight == false, ringed(f.box, 0.6) { return nil } }
            if s.kind == .over, f.tips.1, !f.tips.0, let p = f.path, p.straight, let e = p.ends() {
                f.arrow = (e.first.0, e.last.0); let q = e.last.0, all = s.svg.rect.width * s.svg.rect.height
                f.aim = items.map(\.frame).filter { $0.contains(q) && $0.height < 90 && $0.width * $0.height < all / 12 }.min { $0.width * $0.height < $1.width * $1.height }
            }
            if s.kind == .over, var w = f.words {
                var r = place(w, s)
                func gap(_ e: CGRect) -> CGFloat { hypot(max(e.minX - r.maxX, 0, r.minX - e.maxX), max(e.minY - r.maxY, 0, r.minY - e.maxY)) }
                near = items
                let small = items.filter { $0.frame.height > 6 && $0.frame.height < 64 && $0.frame.width < 460 && !$0.name.isEmpty }, said = w.s.folded
                func far(_ e: CGRect) -> CGFloat { gap(e) + hypot(e.midX - r.midX, e.midY - r.midY) * 0.2 }
                if let p = passage, p.block == block, abs(p.from.minX - r.minX) < 30 || abs(p.from.midX - r.midX) < 30, r.minY > p.from.minY - 2, r.minY - p.from.minY < r.height * 2.4 {
                    // The next line of the same passage: right under the one before, wherever that has gone.
                    f.aim = CGRect(x: p.to.minX, y: p.to.maxY + 2, width: 0, height: 0); passage = (block, r, CGRect(origin: CGPoint(x: p.to.minX, y: p.to.maxY + 2), size: r.size))
                } else if let e = small.filter({ let n = $0.name.folded; return n.count > 2 && said.contains(n) && gap($0.frame) < 90 }).min(by: { far($0.frame) < far($1.frame) }) {
                    // It names the control it is about, in letters of the usual size.
                    w.size = min(w.size, 17); f.words = w; f.aim = e.frame
                } else if w.s.count > 15 {
                    // Whole sentences go beside the paragraph they were written over, not on top of it.
                    w.size = min(w.size, 20); let asked = r, h = paragraph(r, s); var at = r.origin
                    if let (x, h, win) = h {
                        let right = win.maxX - h.maxX - 24, long = w.s.count > 45
                        if long { w.wrap = right > 250 ? min(420, right) : max(260, h.width - 24) }
                        w.anchor = 0; f.words = w; r = place(w, s)
                        at = CGPoint(x: h.minX, y: h.maxY + 8)
                        if h.maxX + 10 + r.width < win.maxX { at = CGPoint(x: h.maxX + 10, y: h.minY) }
                        at.y = max(win.minY + 40, min(at.y, win.maxY - r.height - 6))
                        // It stays with that paragraph, wherever the page takes it.
                        if s.figures.isEmpty, s.tie?.item == nil { s.tie?.item = x; s.tie?.at = h; s.tie?.more = [] }
                    } else { f.words = w; r = place(w, s) }
                    f.aim = CGRect(origin: at, size: .zero); passage = (block, asked, CGRect(origin: at, size: r.size))
                } else { f.aim = small.map(\.frame).filter { gap($0) < 44 }.min { far($0) < far($1) }; if f.aim != nil { w.size = min(w.size, 17); f.words = w } }
            }
            guard sheets.reduce(0, { $0 + $1.figures.count }) < 800 else { return "已经画了 800 笔，先 clear" }
            if blank { blank = false; s.figures.forEach { $0.l.forEach { $0.removeFromSuperlayer() } }; s.figures = []; s.moved = [] }
            made += 1
            if s.figures.isEmpty, let q = f.tips.1 ? f.path?.ends()?.last.0 : CGPoint(x: f.box.midX, y: f.box.midY) { hold(s, q, items) }
            add(f, to: s); return nil
    }
    /// Now and then a model writes sideways places in pixels of its picture instead of thousandths. Nobody rings an empty spot: when there is
    /// nothing under the mark, but something where it would lie if those were pixels, that is what was meant, for the rest of this drawing too.
    private func pixels(_ f: Figure, _ s: Sheet, _ items: [Elem]) -> Figure {
        guard s.kind == .over, Parser.space == .milli, let p = page, abs(p.crop.width - s.svg.rect.width) < 2 else { return f }
        let k = Parser.size.width / 1000, x0 = s.svg.rect.minX
        guard k > 1.08 else { return f }
        func back(_ x: CGFloat) -> CGFloat { x0 + (x - x0) / k }
        if slipped != block {
            // Arrows often stop in the empty space beside a thing; only a ring says plainly what it is about, and the first one settles it.
            guard f.words == nil, !f.tips.0, !f.tips.1, f.path?.straight == false, ruled != block else { return f }
            ruled = block
            let r = f.box, q = CGRect(x: back(r.minX), y: r.minY, width: r.width / k, height: r.height)
            guard clutter(r) < 0.008, clutter(q) > 0.05, !items.contains(where: { $0.frame.height < 90 && $0.frame.intersects(r) }) else { return f }
            slipped = block; Trace.shared.log("slip", ["x": Int(r.midX), "to": Int(q.midX)])
        }
        var m = CGAffineTransform(a: 1 / k, b: 0, c: 0, d: 1, tx: x0 - x0 / k, ty: 0), g = f
        g.path = f.path?.copy(using: &m); g.words?.at.x = back(f.words?.at.x ?? 0); return g
    }
    private var slipped = 0, ruled = 0
    private static func share(_ a: CGRect, _ b: CGRect) -> CGFloat { let i = a.intersection(b); guard !i.isNull else { return 0 }; let x = i.width * i.height; return x / max(1, a.width * a.height + b.width * b.height - x) }
    /// Whether there is a ring here already, drawn for the same request.
    private func ringed(_ r: CGRect, _ much: CGFloat) -> Bool { sheets.contains { s in s.kind == .over && s.task == task && s.figures.contains { $0.f.fill == nil && $0.f.words == nil && !$0.f.tips.1 && $0.f.path?.straight == false && Self.share($0.r, r) > much } } }
    /// A ring that was meant for a control goes around it exactly.
    private func snug(_ f: Figure, _ items: [Elem]) -> Figure {
        guard let p = f.path, !p.straight else { return f }
        let b = p.boundingBoxOfPath; guard b.width > 8, b.height > 8, p.contains(CGPoint(x: b.midX, y: b.midY)) else { return f }
        func share(_ r: CGRect) -> CGFloat { Self.share(r, b) }
        let all = items.map(\.frame).filter { $0.width > 6 && $0.height > 6 }
        // Either it covers much the same ground, or it is drawn right about the middle of something small.
        let fits = all.max { share($0) < share($1) }.flatMap { share($0) > ($0.height < 90 ? 0.3 : 0.65) ? $0 : nil }
        let about = all.filter { $0.height < 60 && abs($0.midX - b.midX) < 14 && abs($0.midY - b.midY) < 12 && b.width * b.height < $0.width * $0.height * 9 && (b.width > $0.width * 0.6 || $0.width < 640 && b.height > $0.height * 0.7) }.min { hypot($0.midX - b.midX, $0.midY - b.midY) < hypot($1.midX - b.midX, $1.midY - b.midY) }
        guard let r = fits ?? about else { return f }
        // A part of a picture is not the picture: something large is meant only when the ring already nearly fits.
        // Something round has to be larger to leave the corners in view.
        let boxy = p.contains(CGPoint(x: b.minX + b.width * 0.08, y: b.minY + b.height * 0.08)), to = r.insetBy(dx: boxy ? -6 : -max(8, r.width * 0.07), dy: boxy ? -6 : -max(7, r.height * 0.24))
        var m = CGAffineTransform(translationX: -b.minX, y: -b.minY).concatenating(CGAffineTransform(scaleX: to.width / b.width, y: to.height / b.height)).concatenating(CGAffineTransform(translationX: to.minX, y: to.minY)), g = f
        g.path = p.copy(using: &m) ?? p; return g
    }
    /// The drawing is complete for now. What ran off the screen is brought back in by making all of it a little smaller.
    func finish() {
        guard let s = current, s.kind != .over, !s.box.isNull else { return }
        let o = panes[s.pane].frame.origin, room = CGRect(origin: .zero, size: panes[s.pane].frame.size).insetBy(dx: 24, dy: 24), b = s.box.offsetBy(dx: -o.x, dy: -o.y)
        var t = CGAffineTransform.identity
        if !room.contains(b) {
            let k = min(1, max(0.45, min(room.width / b.width, room.height / b.height))), w = b.width * k, h = b.height * k
            let x = min(max(b.midX - w / 2, room.minX), max(room.minX, room.maxX - w)), y = min(max(b.midY - h / 2, room.minY), max(room.minY, room.maxY - h))
            t = CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: x - b.minX * k, ty: y - b.minY * k)
        }
        guard t != s.fit else { return }
        s.fit = t; CATransaction.begin(); CATransaction.setAnimationDuration(0.3); turn(s); CATransaction.commit()
    }
    private func turn(_ s: Sheet) { s.root.setAffineTransform(s.fit.concatenating(CGAffineTransform(translationX: s.shift.x, y: s.shift.y))) }
    /// What a question on the bar is about, marked where it lies until it has been answered.
    static let asked = "要动的"
    func stake(_ r: CGRect, tie: Tie?) {
        guard let hue = Svg.colour("#ff9500") else { return }
        open(.over, nil, crop: tie?.from ?? r, tie: tie, fresh: true)
        guard let s = current else { return }; current = nil
        let b = r.insetBy(dx: -3, dy: -2), k = min(9, b.height / 2, b.width / 2)
        add(Figure(path: CGPath(roundedRect: b, cornerWidth: k, cornerHeight: k, transform: nil), stroke: hue, width: 2.5).named(Self.asked), to: s)
    }
    /// The step has been taken: what pointed at it is no longer of use. Papers stay.
    func lift() { for s in sheets where s.kind == .over { s.figures.forEach { $0.l.forEach { $0.removeFromSuperlayer() } }; s.figures = []; s.moved = []; if current === s { current = nil } }; tidy() }
    /// Lines of text underlined, coloured over or framed, just where they stand.
    func underline(_ l: [CGRect], _ a: [String: String]) {
        guard let s = current, s.kind == .over, let first = l.first else { return }
        let how = a["style"] ?? "underline", name = [a["id"] ?? ""].filter { !$0.isEmpty }.first ?? title("重点", s), c = Svg.colour(a["stroke"] ?? a["fill"] ?? "") ?? (how.hasPrefix("high") ? Svg.colour("yellow")! : Svg.colour("red")!)
        if s.figures.isEmpty { hold(s, CGPoint(x: first.minX, y: first.midY), near) }
        for r in l {
            made += 1
            if how.hasPrefix("high") { add(Figure(path: CGPath(roundedRect: r.insetBy(dx: -2, dy: -1), cornerWidth: 4, cornerHeight: 4, transform: nil), fill: c.copy(alpha: 0.38)).named(name), to: s) }
            else if how.hasPrefix("box") { add(Figure(path: CGPath(roundedRect: r.insetBy(dx: -5, dy: -3), cornerWidth: 6, cornerHeight: 6, transform: nil), stroke: c, width: 3).named(name), to: s) }
            else { let p = CGMutablePath(); p.move(to: CGPoint(x: r.minX, y: r.maxY + 1)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY + 1)); add(Figure(path: p, stroke: c, width: 3).named(name), to: s) }
        }
    }
    /// The same, tied to the very words it lies under, wherever they are on the page now. False when they are marked already.
    @discardableResult func underline(_ l: [CGRect], _ a: [String: String], on node: AXUIElement, at: CGRect, view: AXUIElement?, tie: Tie) -> Bool {
        guard let first = l.first else { return false }
        if sheets.contains(where: { s in s.tie?.item.map { CFEqual($0, node) } == true && s.figures.contains { abs($0.r.minX + s.shift.x - first.minX) < 12 && abs($0.r.midY + s.shift.y - (a["style"] == nil || a["style"] == "underline" ? first.maxY : first.midY)) < 8 } }) { return false }
        var t = tie; t.item = node; t.at = at; t.view = view; t.more = []
        let was = current, w = AX.rect(t.window)
        open(.over, nil, crop: tie.from, tie: t, fresh: true); underline(l, a)
        if let s = current { s.window = CGPoint(x: w.minX - t.from.minX, y: w.minY - t.from.minY); if let view { veil(s, AX.rect(view)) } }
        // The sheet that was open stays open, though nothing may lie on it yet.
        if let was, !sheets.contains(where: { $0 === was }) { panes[was.pane].board.addSublayer(was.root); sheets.append(was) }
        current = was; return true
    }
    /// Shows only what lies within the part of the window that scrolls.
    private func veil(_ s: Sheet, _ port: CGRect) {
        let o = panes[s.pane].frame.origin, r = port.offsetBy(dx: -o.x - s.shift.x, dy: -o.y - s.shift.y)
        if s.root.mask?.frame == r { return }
        let m = s.root.mask ?? { let l = CALayer(); l.backgroundColor = CGColor(gray: 0, alpha: 1); return l }()
        m.frame = r; if s.root.mask == nil { s.root.mask = m }
    }
    /// The controls of the page being drawn on.
    var near: [Elem] = []
    /// A ring around one thing, with a few words to it.
    func mark(_ r: CGRect, _ t: String, tie: Tie?) {
        // Written both ways in one go, it is still one thing to show.
        let done = ringed(r, 0.35), told = done && sheets.contains { $0.kind == .over && $0.task == task && $0.figures.contains { $0.f.words != nil } }
        if done, t.isEmpty || told { return }
        open(.over, nil, crop: tie?.from ?? r, tie: tie, fresh: true)
        guard let s = current else { return }; current = nil; let name = title("圈", s)
        let b = r.insetBy(dx: -5, dy: -5), k = min(12, b.height / 2)
        if !done { add(Figure(path: CGPath(roundedRect: b, cornerWidth: min(k, b.width / 2), cornerHeight: k, transform: nil), stroke: Svg.accent, width: 4).named(name), to: s) }
        guard !t.isEmpty else { return }
        let size = 17 * Prefs.letters, below = b.maxY + size * 2.4 < panes[s.pane].frame.maxY
        add(Figure(words: .init(s: t, at: CGPoint(x: b.minX + 10, y: below ? b.maxY + size * 1.55 : b.minY - size * 0.75), size: size, anchor: 0, bold: true, angle: 0)).named(name), to: s)
    }
    /// A name for a stroke that was given none, so that it can be spoken of later.
    private func title(_ kind: String, _ s: Sheet) -> String { let all = Set(sheets.flatMap { $0.figures.flatMap(\.f.names) }); return (1...).lazy.map { "\(kind)\($0)" }.first { !all.contains($0) }! }
    /// Ties a sheet to what lies beneath its first stroke, so that it scrolls along.
    private func hold(_ s: Sheet, _ q: CGPoint, _ items: [Elem]) {
        guard s.tie != nil, s.tie?.item == nil else { return }
        func far(_ r: CGRect) -> CGFloat { hypot(max(r.minX - q.x, 0, q.x - r.maxX), max(r.minY - q.y, 0, q.y - r.maxY)) }
        let near = items.filter { $0.frame.width > 1 && $0.frame.height > 1 }.min { (far($0.frame), $0.frame.width * $0.frame.height) < (far($1.frame), $1.frame.width * $1.frame.height) }
        if let near, far(near.frame) < 260 { s.tie?.item = near.ref; s.tie?.at = near.frame }
        s.tie?.more = items.filter { x in x.frame.width > 1 && x.frame.height > 1 && x.frame.height < 200 && far(x.frame) < 420 && (near.map { !CFEqual($0.ref, x.ref) } ?? true) }.sorted { far($0.frame) < far($1.frame) }.prefix(6).map { ($0.ref, $0.frame) }
    }
    /// The newest picture of what is drawn over: a label looks for an empty spot in it.
    var page: (look: Reflex.Small, crop: CGRect)?
    /// When that picture was taken.
    var taken = 0.0
    /// How much there is to see in a place, from 0 for a plain ground.
    private func clutter(_ r: CGRect) -> CGFloat {
        guard let (k, c) = page, c.width > 0, c.height > 0 else { return 0 }
        let x0 = Int((r.minX - c.minX) / c.width * CGFloat(k.w)), x1 = Int((r.maxX - c.minX) / c.width * CGFloat(k.w)), y0 = Int((r.minY - c.minY) / c.height * CGFloat(k.h)), y1 = Int((r.maxY - c.minY) / c.height * CGFloat(k.h))
        guard x1 > x0, y1 > y0 else { return 0 }
        var n = 0, hit = 0
        for y in y0...y1 { for x in x0...x1 { n += 1; guard x > 0, y > 0, x < k.w, y < k.h else { hit += n % 12 == 0 ? 1 : 0; continue }
            let i = (y * k.w + x) * 3, a = i - 3, b = i - k.w * 3
            func far(_ j: Int) -> Bool { abs(Int(k.px[i]) - Int(k.px[j])) + abs(Int(k.px[i + 1]) - Int(k.px[j + 1])) + abs(Int(k.px[i + 2]) - Int(k.px[j + 2])) > 45 }
            if far(a) || far(b) { hit += 1 } } }
        return CGFloat(hit) / CGFloat(n)
    }
    /// The nearest place for a label where it hides neither the page nor what it speaks of.
    private var side = (block: -1, at: 0)
    /// The passage being written line by line: where its last line was asked for, and where it went.
    private var passage: (block: Int, from: CGRect, to: CGRect)?
    /// The paragraph some words were written over, and the window it is in.
    private func paragraph(_ r: CGRect, _ s: Sheet) -> (AXUIElement, CGRect, CGRect)? {
        guard let t = s.tie else { return nil }
        let w = AX.rect(t.window), app = AXUIElementCreateApplication(t.pid)
        for p in [CGPoint(x: r.midX, y: r.midY), CGPoint(x: r.minX - 24, y: r.midY), CGPoint(x: r.midX, y: r.minY - 24)] {
            var e: AXUIElement?
            guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &e) == .success else { continue }
            for _ in 0..<5 { guard let x = e, ["AXStaticText", "AXLink", "AXImage"].contains(AX.str(x, kAXRoleAttribute)) else { break }; e = AX.elem(x, kAXParentAttribute) }
            guard let x = e else { continue }
            let h = AX.rect(x); if h.width > 80, h.height > 12, h.height < w.height * 0.7, h.width < w.width * 0.95 { return (x, h, w) }
        }
        return nil
    }
    private func settle(_ r: CGRect, in s: Sheet, but me: Int?, home: CGRect? = nil) -> CGPoint {
        let room = panes[s.pane].frame.insetBy(dx: 6, dy: 6)
        func cost(_ d: CGPoint) -> CGFloat {
            let q = r.offsetBy(dx: d.x, dy: d.y), area = q.width * q.height
            var c = min(1, clutter(q) * 5) + hypot(d.x, d.y) / 420
            if let p = page?.crop, !p.contains(q) { c += 0.25 }
            for t in sheets where t.kind == .over { for (i, x) in t.figures.enumerated() where !(t === s && i == me) {
                let o = x.r.offsetBy(dx: t.shift.x, dy: t.shift.y)
                if x.f.words != nil { let v = o.insetBy(dx: -5, dy: -5).intersection(q); if !v.isNull { c += 0.6 + 2 * v.width * v.height / area }; continue }
                if x.f.tips.1, let e = x.f.path?.ends()?.last.0 { if q.insetBy(dx: -10, dy: -10).contains(e), x.block != block || !r.insetBy(dx: -34, dy: -34).contains(e) { c += 3 } }
                else if o.width * o.height < 200_000 { let v = o.insetBy(dx: -4, dy: -4).intersection(q); if !v.isNull { c += 0.3 + 1.5 * v.width * v.height / area } }
            } }
            return c
        }
        // What names or translates a control stands right beside it: a word far away belongs to nothing, however empty the spot.
        if let h = home, h.width == 0 { return CGPoint(x: h.minX - r.minX, y: h.minY - r.minY) }
        if let h = home {
            let g = 6.0, row = r.height + 4, spots = [(h.midX - r.width / 2, h.maxY + g), (h.midX - r.width / 2, h.minY - g - r.height), (h.maxX + g, h.midY - r.height / 2), (h.minX - g - r.width, h.midY - r.height / 2), (h.midX - r.width / 2, h.maxY + g + row), (h.midX - r.width / 2, h.minY - g - r.height - row)]
            func hit(_ q: CGRect) -> CGFloat {
                var c = min(1, clutter(q) * 5) * 0.15
                for t in sheets where t.kind == .over { for (i, x) in t.figures.enumerated() where !(t === s && i == me) && x.f.words != nil { let v = x.r.offsetBy(dx: t.shift.x, dy: t.shift.y).insetBy(dx: -2, dy: -2).intersection(q); if !v.isNull { c += 2 + v.width * v.height / (q.width * q.height) } } }
                if let p = page?.crop, !p.contains(q) { c += 1 }
                // The names next to it are to stay readable too.
                for e in near where e.frame.height > 6 && e.frame.height < 64 && e.frame.width < 460 && !e.frame.insetBy(dx: 2, dy: 2).intersects(h) { let v = e.frame.intersection(q); if !v.isNull { c += 1.2 * v.width * v.height / max(1, e.frame.width * e.frame.height) } }
                return c
            }
            let l = spots.enumerated().compactMap { i, p -> (CGFloat, CGPoint, Int)? in
                var q = CGRect(x: p.0, y: p.1, width: r.width, height: r.height); q.origin.x = min(max(q.minX, room.minX), max(room.minX, room.maxX - q.width)); guard room.contains(q) else { return nil }
                // A row of names has them all on the same side.
                return (hit(q) + CGFloat(i) * 0.06 - (side.block == block && side.at == i ? 0.4 : 0), CGPoint(x: q.minX - r.minX, y: q.minY - r.minY), i) }
            if let b = l.min(by: { $0.0 < $1.0 }), b.0 < 2 { side = (block, b.2); return b.1 }
        }
        var best = CGPoint.zero, low = cost(.zero) - 0.12
        if low < 0 { return .zero }
        for x in stride(from: -240.0, through: 240, by: 30) { for y in stride(from: -180.0, through: 180, by: 20) {
            let d = CGPoint(x: x, y: y); guard room.contains(r.offsetBy(dx: x, dy: y)) else { continue }
            let c = cost(d); if c < low { low = c; best = d }
        } }
        return best
    }
    /// An arrow that starts from a label starts from its edge, wherever the label has gone, and ends at the edge of the control it points at.
    /// Written together, an arrow that runs into its own label was meant the other way round.
    private func tied(_ f: Figure, _ s: Sheet, block own: Int) -> Figure {
        guard let a = f.arrow else { return f }
        var (tail, tip) = a, from: CGRect?
        func away(_ r: CGRect, _ q: CGPoint) -> CGFloat { hypot(max(r.minX - q.x, 0, q.x - r.maxX), max(r.minY - q.y, 0, q.y - r.maxY)) }
        func label(_ q: CGPoint, _ far: CGFloat) -> CGRect? { s.moved.filter { $0.block == own && away($0.from, q) < far }.min { away($0.from, q) < away($1.from, q) }?.to }
        if let r = label(tail, 80), away(r, tip) > 4 { from = r } else if let r = label(tip, 34) { (tail, tip) = (tip, tail); from = r }
        /// Where the way from the middle of a box to a point crosses its edge.
        func edge(_ r: CGRect, _ q: CGPoint) -> CGPoint { let c = CGPoint(x: r.midX, y: r.midY), dx = q.x - c.x, dy = q.y - c.y, k = min(1, min(dx == 0 ? .infinity : r.width / 2 / abs(dx), dy == 0 ? .infinity : r.height / 2 / abs(dy))); return CGPoint(x: c.x + dx * k, y: c.y + dy * k) }
        if let r = from { tail = edge(r.insetBy(dx: -3, dy: -3), tip) }
        if let r = f.aim?.insetBy(dx: -5, dy: -5), r.contains(tip), !r.contains(tail) { tip = edge(r, tail) }
        let q = CGMutablePath(); q.move(to: tail); q.addLine(to: tip); var g = f; g.path = q; return g
    }
    private func add(_ raw: Figure, to s: Sheet) {
        var f = raw, first = CGRect.null
        if f.names.isEmpty { f.names = [title(f.words != nil ? "字" : f.tips.0 || f.tips.1 ? "箭头" : f.path?.straight == true ? "线" : f.fill == nil ? "圈" : "图", s)] }
        if s.kind == .over {
            if let w = f.words {
                let r = place(w, s); first = r
                let d = settle(r, in: s, but: nil, home: f.aim); f.words!.at.x += d.x; f.words!.at.y += d.y; f.aim = nil
                s.moved.removeAll { $0.from == r }; s.moved.append((r, r.offsetBy(dx: d.x, dy: d.y), block))
            } else { f = tied(f, s, block: block) }
        }
        put(f, s)
        guard s.kind == .over else { return }
        if !first.isNull {
            // Arrows already drawn follow the label they came from.
            for i in s.figures.indices where s.figures[i].f.words == nil { let was = s.figures[i].f, now = tied(was, s, block: s.figures[i].block); if was.path != now.path { swap(i, now, s) } }
        } else if f.tips.1, let e = f.path?.ends()?.last.0, let i = s.figures.firstIndex(where: { $0.f.words != nil && $0.block != block && $0.r.insetBy(dx: -8, dy: -8).contains(e) }) {
            // It points at something that a label is lying on.
            let r = s.figures[i].r, d = settle(r, in: s, but: i); guard d != .zero else { return }
            var g = s.figures[i].f; g.words!.at.x += d.x; g.words!.at.y += d.y; swap(i, g, s)
            if let m = s.moved.firstIndex(where: { $0.to == r }) { s.moved[m].to = r.offsetBy(dx: d.x, dy: d.y) }
            for k in s.figures.indices { let was = s.figures[k].f, now = tied(was, s, block: s.figures[k].block); if was.path != now.path { swap(k, now, s) } }
        }
    }
    /// The same stroke in another place, without drawing it all over again.
    private func swap(_ i: Int, _ f: Figure, _ s: Sheet) {
        let l = layers(f, s, panes[s.pane].frame.origin), old = s.figures[i].l, mine = [l.under, l.over].compactMap { $0 }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (k, x) in [(s.under, l.under), (s.over, l.over)] { guard let x else { continue }; if let o = old.first(where: { $0.superlayer === k }) { k.replaceSublayer(o, with: x) } else { k.addSublayer(x) } }
        CATransaction.commit(); s.figures[i] = (f, mine, f.words.map { place($0, s) } ?? f.box, s.figures[i].block)
    }
    /// Where a label over the page comes to lie, its dark ground included.
    private func place(_ w: Figure.Words, _ s: Sheet) -> CGRect {
        guard s.kind == .over else { return Figure(words: w).box }
        let l = Self.lettering(w, nil, tag: true, scale: 1, room: panes[s.pane].frame.width * 0.6, dry: true), z = l.size
        var p = CGPoint(x: w.at.x - l.inset.x - (z.width - l.inset.x * 2) * w.anchor, y: w.at.y - l.inset.y); let b = panes[s.pane].frame.insetBy(dx: 6, dy: 6)
        p.x = min(max(p.x, b.minX), max(b.minX, b.maxX - z.width)); p.y = min(max(p.y, b.minY), max(b.minY, b.maxY - z.height))
        return CGRect(origin: p, size: z)
    }
    private func put(_ f: Figure, _ s: Sheet) {
        // The same name again, written later: the new strokes take the place of the old ones, at the same depth.
        var z: Double?
        // One cell rewritten leaves the rest of its table alone.
        for n in f.loose ? f.names.suffix(1) : f.names[...] {
            guard let old = s.figures.first(where: { $0.block < block && $0.f.names.contains(n) }) else { continue }
            s.figures.filter { $0.block < block && $0.f.names.contains(n) }.forEach { $0.l.forEach { $0.removeFromSuperlayer() } }
            s.figures.removeAll { $0.block < block && $0.f.names.contains(n) }; z = min(z ?? .infinity, old.f.z); slot = (n, z!)
        }
        if let n = f.behind, let i = s.figures.firstIndex(where: { $0.f.names.contains { $0.folded == n.folded } }) { z = ((i > 0 ? s.figures[i - 1].f.z : s.figures[i].f.z - 1) + s.figures[i].f.z) / 2 }
        else if z == nil, let k = slot, f.names.contains(k.name) { z = k.z + 1e-6 }
        else if z == nil, let n = f.names.first(where: { left[$0.folded].map { $0.sheet == ObjectIdentifier(s) && $0.task == task } == true }), let k = left.removeValue(forKey: n.folded) { z = k.z; slot = (n, k.z) }
        if let z, slot.map({ f.names.contains($0.name) }) == true { slot!.z = z }
        top += 1
        var f = f; f.z = z ?? top
        var at = z.map { z in s.figures.firstIndex { $0.f.z > z } ?? s.figures.count }
        // Words on top of older words are always meant instead of them.
        if f.words != nil {
            let r = place(f.words!, s), over = { (e: (f: Figure, l: [CALayer], r: CGRect, block: Int)) -> Bool in guard e.f.words != nil, e.block < self.block else { return false }; let i = e.r.intersection(r); return !i.isNull && i.width * i.height > 0.5 * min(e.r.width * e.r.height, r.width * r.height) }
            if s.figures.contains(where: over) { s.figures.filter(over).forEach { $0.l.forEach { $0.removeFromSuperlayer() } }; s.figures.removeAll(where: over); at = at.map { min($0, s.figures.count) } }
        }
        // Over a page that has been scrolled it may lie on an older sheet.
        if s.kind == .over { for t in sheets where t !== s && t.kind == .over { let old = t.figures.filter { !Set($0.f.names).isDisjoint(with: f.names) }; if !old.isEmpty { old.forEach { $0.l.forEach { $0.removeFromSuperlayer() } }; t.figures.removeAll { !Set($0.f.names).isDisjoint(with: f.names) } } } }
        // What a large new ground covers cannot be seen any more, and what is half covered looks like a mistake.
        if s.kind != .over, let c = f.fill, c.alpha > 0.95, f.opacity > 0.95, f.path != nil {
            let b = f.box, page = s.svg.view.applying(s.svg.base)
            if b.width * b.height > page.width * page.height * 0.25 {
                let under = { (e: (f: Figure, l: [CALayer], r: CGRect, block: Int)) -> Bool in guard Set(e.f.names).isDisjoint(with: f.names) else { return false }; let i = e.r.intersection(b); return !i.isNull && i.width * i.height > (e.f.words != nil ? 0.4 : 0.9) * e.r.width * e.r.height }
                // Only what lies beneath it: what stands in front stays.
                for i in (0..<(at ?? s.figures.count)).reversed() where under(s.figures[i]) { s.figures[i].l.forEach { $0.removeFromSuperlayer() }; s.figures.remove(at: i); at = at.map { $0 - 1 } }
            }
        }
        // Words written into a box are kept within it.
        if s.kind != .over, let w = f.words, w.angle == 0 {
            let r = place(w, s), mid = CGPoint(x: r.midX, y: r.midY)
            if let b = s.figures.filter({ $0.f.words == nil && $0.f.path?.isShape == true && $0.r.contains(mid) && $0.r.height >= r.height * 0.9 }).map(\.r).min(by: { $0.width * $0.height < $1.width * $1.height }), r.width > b.width - 16, b.width > 40 {
                f.words!.size *= max(0.6, (b.width - 20) / r.width)
            }
        }
        let was = empty, o = panes[s.pane].frame.origin, l = layers(f, s, o)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (k, x) in [(s.under, l.under), (s.over, l.over)] { guard let x else { continue }
            if let at, let above = s.figures[at...].lazy.compactMap({ e in e.l.first { $0.superlayer === k } }).first { k.insertSublayer(x, below: above) } else { k.addSublayer(x) } }
        CATransaction.commit()
        let mine = [l.under, l.over].compactMap { $0 }
        let r = f.words.map { place($0, s) } ?? f.box
        if let at { s.figures.insert((f, mine, r, block), at: at) } else { s.figures.append((f, mine, r, block)) }
        added()
        appear(f, l.under, l.over)
        if s.kind != .over, f.words != nil || f.tips.1 { apart(s) }
        panes[s.pane].panel?.orderFrontRegardless()
        if was { changed(true) }
        if s.tie != nil { follow() }
    }
    /// An arrow on a paper begins and ends beside the words it joins, not in the middle of them.
    private func apart(_ s: Sheet) {
        let words = s.figures.filter { $0.f.words != nil && $0.f.words!.angle == 0 }.map { $0.r.insetBy(dx: -4, dy: 1) }
        for i in s.figures.indices { let f = s.figures[i].f
            guard f.tips.1 || f.tips.0, let p = f.path, p.straight, let e = p.ends() else { continue }
            var a = e.first.0, b = e.last.0; let was = (a, b)
            for r in words where !(r.contains(a) && r.contains(b)) {
                func out(_ q: CGPoint, _ to: CGPoint) -> CGPoint { var lo = 0.0, hi = 1.0; for _ in 0..<12 { let m = (lo + hi) / 2; if r.contains(CGPoint(x: q.x + (to.x - q.x) * m, y: q.y + (to.y - q.y) * m)) { lo = m } else { hi = m } }; return CGPoint(x: q.x + (to.x - q.x) * hi, y: q.y + (to.y - q.y) * hi) }
                if r.contains(a) { a = out(a, b) } else if r.contains(b) { b = out(b, a) }
            }
            guard a != was.0 || b != was.1, hypot(b.x - a.x, b.y - a.y) > 24 else { continue }
            let q = CGMutablePath(); q.move(to: a); q.addLine(to: b); var g = f; g.path = q; swap(i, g, s)
        }
    }
    private func layers(_ f: Figure, _ s: Sheet, _ o: CGPoint) -> (under: CALayer?, over: CALayer?) {
        let flat = s.kind == .over, px = panes[s.pane].scale
        if let w = f.words {
            let l = Self.lettering(w, f.fill, tag: flat, scale: px, room: panes[s.pane].frame.width * 0.6)
            guard let front = l.front else { return (nil, nil) }
            let a = CALayer(); a.contents = front; a.contentsScale = px; a.opacity = Float(f.opacity)
            let size = CGSize(width: CGFloat(front.width) / px, height: CGFloat(front.height) / px)
            var p = CGPoint(x: w.at.x - o.x - l.inset.x - (size.width - l.inset.x * 2) * w.anchor, y: w.at.y - o.y - l.inset.y)
            // A label at the edge is moved in rather than cut off.
            if flat { let b = panes[s.pane].board.bounds.insetBy(dx: 6, dy: 6); p.x = min(max(p.x, b.minX), max(b.minX, b.maxX - size.width)); p.y = min(max(p.y, b.minY), max(b.minY, b.maxY - size.height)) }
            a.frame = CGRect(origin: p, size: size)
            var c: CALayer?
            if !f.bare, let back = l.back { let x = CALayer(); x.contents = back; x.contentsScale = px; x.frame = a.frame; c = x }
            if w.angle != 0 { for x in [a, c].compactMap({ $0 }) { let pin = CGPoint(x: w.at.x - o.x, y: w.at.y - o.y), fr = x.frame; x.anchorPoint = CGPoint(x: (pin.x - fr.minX) / fr.width, y: (pin.y - fr.minY) / fr.height); x.position = pin; x.setAffineTransform(CGAffineTransform(rotationAngle: w.angle)) } }
            return (c, a)
        }
        guard let raw = f.path else { return (nil, nil) }
        var m = CGAffineTransform(translationX: -o.x, y: -o.y); let p = raw.copy(using: &m) ?? raw
        let whole = CALayer(), line = CAShapeLayer(), halo = CAShapeLayer(), own = f.fill.map { $0.alpha > 0.3 ? $0 : nil } ?? f.stroke, white = CGColor(gray: (own?.light ?? 0) > 0.72 && (f.fill == nil || f.stroke == nil || f.stroke!.light > 0.72) ? 0.13 : 1, alpha: flat ? 0.75 : 1)
        whole.opacity = Float(f.opacity)
        if let c = f.fill { let l = CAShapeLayer(); l.path = p; l.fillColor = c; l.fillRule = f.hole ? .evenOdd : .nonZero; l.name = "fill"; whole.addSublayer(l) }
        line.path = p; line.fillColor = nil; line.strokeColor = f.stroke; line.lineWidth = f.stroke == nil ? 0 : f.width; line.name = "line"
        line.lineCap = f.round ? .round : .butt; line.lineJoin = f.round ? .round : .miter; if !f.dash.isEmpty { line.lineDashPattern = f.dash.map { NSNumber(value: Double($0)) } }
        halo.path = p; halo.strokeColor = white; halo.fillColor = f.fill == nil ? nil : white; halo.lineWidth = f.width + (flat ? 3.5 : f.fill != nil ? 14 : min(14, max(5, 3 + f.width))); halo.lineCap = .round; halo.lineJoin = .round; halo.name = "line"
        // Under a line of text the edging would hide the line below.
        if flat, p.straight, !f.tips.0, !f.tips.1 { halo.strokeColor = nil }
        // What one is meant to see through gets nothing put behind it.
        if flat, let c = f.fill, c.alpha < 0.7 { halo.fillColor = nil; halo.strokeColor = nil }
        // A tip at the end: the line stops inside it instead of sticking out in front.
        if f.stroke != nil, f.tips.0 || f.tips.1, let e = p.ends() {
            let size = max(17, f.width * 3.6), long = max(1, p.length)
            func tip(_ a: (CGPoint, CGPoint)) {
                let d = atan2(a.0.y - a.1.y, a.0.x - a.1.x), t = CGMutablePath()
                t.move(to: a.0); for k in [-1.0, 1.0] { t.addLine(to: CGPoint(x: a.0.x - size * cos(d + k * 0.46), y: a.0.y - size * sin(d + k * 0.46))) }; t.closeSubpath()
                for (into, c, w) in [(whole, f.stroke!, CGFloat(2)), (halo as CALayer, white, 7)] { let l = CAShapeLayer(); l.path = t; l.fillColor = c; l.strokeColor = c; l.lineWidth = w; l.lineJoin = .round; l.name = "tip"; into.addSublayer(l) }
            }
            line.lineCap = .butt; halo.lineCap = .butt
            if f.tips.1 { tip(e.last); line.strokeEnd = max(0.02, 1 - size * 0.6 / long); halo.strokeEnd = line.strokeEnd }
            if f.tips.0 { tip(e.first); line.strokeStart = min(0.98, size * 0.6 / long); halo.strokeStart = line.strokeStart }
        }
        if f.stroke != nil { whole.insertSublayer(line, at: UInt32(f.fill == nil ? 0 : 1)) }
        return (f.bare ? nil : halo, whole)
    }
    /// Drawn the way a hand would, one stroke after another, but never far behind what is being written.
    private func appear(_ f: Figure, _ under: CALayer?, _ over: CALayer?) {
        guard real, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let now = CACurrentMediaTime(), late = max(0, next - now), long = f.stroke == nil ? 0 : f.path?.length ?? 0
        let d = (f.stroke == nil ? 0.16 : min(0.45, max(0.12, Double(long) / 2200))) * (late > 0.7 ? 0.35 : 1), at = max(now, next)
        next = at + d * 0.8
        func run(_ l: CALayer, _ key: String, _ from: Double, _ delay: Double, _ time: Double) {
            let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.beginTime = l.convertTime(at + delay, from: nil); a.duration = time; a.fillMode = .backwards; a.timingFunction = CAMediaTimingFunction(name: .easeOut); l.add(a, forKey: key)
        }
        for w in [under, over].compactMap({ $0 }) {
            if f.path == nil || f.stroke == nil { run(w, "opacity", 0, 0, d); continue }
            for l in [w] + (w.sublayers ?? []) { switch l.name { case "line": run(l, "strokeEnd", Double((l as? CAShapeLayer)?.strokeStart ?? 0), 0, d); if f.fill != nil, w === under { run(l, "opacity", 0, d * 0.4, d * 0.6) }; case "fill": run(l, "opacity", 0, d * 0.5, d * 0.7); case "tip": run(l, "opacity", 0, d * 0.75, d * 0.25); default: break } }
        }
    }
    /// Words as a picture. Over a page they get a dark tag, so that they can be read whatever lies beneath.
    private static func lettering(_ w: Figure.Words, _ c: CGColor?, tag: Bool, scale: CGFloat, room: CGFloat, dry: Bool = false) -> (front: CGImage?, back: CGImage?, inset: CGPoint, size: CGSize) {
        let size = tag ? max(17 * Prefs.letters, w.size * Prefs.letters) : max(13, w.size)
        var colour = c.flatMap { NSColor(cgColor: $0) } ?? (tag ? .white : .black)
        if tag { let u = colour.usingColorSpace(.sRGB) ?? .white; if 0.3 * u.redComponent + 0.59 * u.greenComponent + 0.11 * u.blueComponent < 0.45 { colour = .white } }
        let font = NSFont.systemFont(ofSize: size, weight: w.bold || tag ? .semibold : .medium), wrap = NSMutableParagraphStyle(); wrap.alignment = w.anchor == 0.5 ? .center : .left
        let s = NSAttributedString(string: w.s, attributes: [.font: font, .foregroundColor: colour, .paragraphStyle: wrap])
        let b = s.boundingRect(with: NSSize(width: w.wrap > 0 ? max(size * 6, w.wrap) : tag ? max(240, room) : 10_000, height: 10_000), options: [.usesLineFragmentOrigin])
        let pad = tag ? CGPoint(x: size * 0.62, y: size * 0.34) : CGPoint(x: size * 0.3, y: size * 0.3), z = CGSize(width: ceil(b.width) + pad.x * 2, height: ceil(b.height) + pad.y * 2)
        if dry { return (nil, nil, CGPoint(x: pad.x, y: pad.y + font.ascender), z) }
        func make(_ body: (NSRect) -> Void) -> CGImage? {
            guard let x = CGContext(data: nil, width: Int(z.width * scale), height: Int(z.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            x.setLineJoin(.round); x.setLineCap(.round); x.scaleBy(x: scale, y: scale); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: x, flipped: false)
            body(NSRect(x: pad.x, y: pad.y, width: ceil(b.width), height: ceil(b.height))); NSGraphicsContext.restoreGraphicsState(); return x.makeImage()
        }
        let front = make { r in
            if tag { NSColor(white: 0.06, alpha: 0.93).setFill(); NSBezierPath(roundedRect: NSRect(origin: .zero, size: z), xRadius: size * 0.6, yRadius: size * 0.6).fill() }
            s.draw(with: r, options: [.usesLineFragmentOrigin])
        }
        let back = tag ? nil : make { r in
            let o = NSMutableAttributedString(attributedString: s), rim = NSColor(white: colour.cgColor.light > 0.72 ? 0.13 : 1, alpha: 1); o.addAttributes([.strokeColor: rim, .foregroundColor: rim, .strokeWidth: -22], range: NSRange(location: 0, length: o.length)); o.draw(with: r, options: [.usesLineFragmentOrigin])
        }
        // From the top of the picture down to where the letters stand.
        return (front, back, CGPoint(x: pad.x, y: pad.y + font.ascender), z)
    }

    // MARK: wiping

    /// Everything, one stroke by its name, or one sheet. Says how much has gone.
    @discardableResult func wipe(_ name: String?) -> Int {
        var n = 0
        CATransaction.begin(); CATransaction.setAnimationDuration(0.18)
        for s in sheets {
            if let name, let i = s.figures.firstIndex(where: { $0.f.names.contains { $0.folded == name.folded } }) { left[name.folded] = (ObjectIdentifier(s), s.figures[i].f.z, task) }
            for i in s.figures.indices.reversed() where name == nil || s.figures[i].f.names.contains { $0.folded == name!.folded } || s.figures[i].f.words?.s.folded == name!.folded { s.figures[i].l.forEach { $0.removeFromSuperlayer() }; s.figures.remove(at: i); n += 1 }
        }
        CATransaction.commit(); tidy(); return n
    }
    private func drop(_ s: Sheet) { s.figures = []; if current === s { current = nil }; tidy() }
    private func tidy() {
        // The sheet being drawn on stays, wiped or not: the next stroke belongs there.
        for s in sheets where s.figures.isEmpty && s !== current { s.root.removeFromSuperlayer() }
        sheets.removeAll { $0.figures.isEmpty && $0 !== current }
        for (i, p) in panes.enumerated() where !sheets.contains(where: { $0.pane == i && !$0.figures.isEmpty }) { p.panel?.orderOut(nil) }
        if empty { watch?.cancel(); watch = nil; next = 0; changed(false) }
    }

    // MARK: staying with what it is about

    private func follow() {
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(110))
                guard let self, !Task.isCancelled else { return }
                let l = self.sheets.filter { $0.tie != nil }.map { (id: ObjectIdentifier($0), tie: $0.tie!, box: $0.box, shift: $0.shift) }
                if l.isEmpty { self.watch = nil; return }
                let r = await Task.detached(priority: .utility) { Self.where(l) }.value
                guard !Task.isCancelled else { return }
                CATransaction.begin(); CATransaction.setDisableActions(true)
                for (id, w) in r { guard let s = self.sheets.first(where: { ObjectIdentifier($0) == id }) else { continue }
                    guard let w else {
                        self.drop(s); continue
                    }
                    if w.shift != s.shift {
                        // Right after a page has loaded its controls may first be reported in the wrong place. Nothing has moved then, as the picture shows.
                        if self.still(s.since) == true, w.window == s.window, s.tie?.item != nil {
                            // The picture is a moment behind, so it is given one.
                            s.puzzled += 1; if s.puzzled < 4 { continue }
                            s.tie!.at = s.tie!.at.offsetBy(dx: w.shift.x - s.shift.x, dy: w.shift.y - s.shift.y); Trace.shared.log("steady", ["dy": Int(w.shift.y - s.shift.y)])
                        } else { s.shift = w.shift; s.since = nowMs(); self.turn(s) }
                        s.puzzled = 0; s.window = w.window
                    }
                    if let p = w.port { self.veil(s, p) }
                    if w.seen != s.seen { s.seen = w.seen; s.root.opacity = w.seen ? 1 : 0 }
                    if w.loose { s.tie?.item = nil }
                    // A page that has just been opened may still give its old address the first time it is asked, so the third answer counts.
                    s.ticks += 1; if s.ticks == 3, let t = s.tie { let u = await Task.detached { AX.page(t.window).flatMap { AX.attr($0.area, "AXURL") as? URL } }.value; s.tie?.url = u }
                }
                CATransaction.commit()
            }
        }
    }
    /// How far each has moved and whether it can be seen; nil when what it was about is gone for good.
    nonisolated private static func `where`(_ l: [(id: ObjectIdentifier, tie: Tie, box: CGRect, shift: CGPoint)]) -> [(ObjectIdentifier, (shift: CGPoint, seen: Bool, loose: Bool, window: CGPoint, port: CGRect?)?)] {
        let on = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return l.map { x in
            let t = x.tie, w = AX.rect(t.window)
            guard w.width > 1 else { return (x.id, nil) }
            var shift = CGPoint(x: w.minX - t.from.minX, y: w.minY - t.from.minY), loose = false; let window = shift
            if let i = t.item {
                let r = AX.rect(i), said = t.more.compactMap { m -> CGPoint? in let q = AX.rect(m.item); return q.width > 0 ? CGPoint(x: q.minX - m.at.minX, y: q.minY - m.at.minY) : nil }, own = r.width > 0 ? CGPoint(x: r.minX - t.at.minX, y: r.minY - t.at.minY) : nil
                let all = (own.map { [$0] } ?? []) + said
                func like(_ p: CGPoint) -> Int { all.filter { abs($0.x - p.x) < 4 && abs($0.y - p.y) < 4 }.count }
                if let own, like(own) * 2 >= all.count || all.count < 3 { shift = own }
                else if let most = all.max(by: { like($0) < like($1) }) { shift = most }
                else if let u = t.url, let now = AX.page(t.window).flatMap({ AX.attr($0.area, "AXURL") as? URL }), !Agent.same(u, now) { Trace.shared.log("dropped", Prefs.headless ? ["from": u.absoluteString, "to": now.absoluteString] : [:]); return (x.id, nil) }
                else { shift = x.shift; loose = true }
            }
            shift = CGPoint(x: shift.x.rounded(), y: shift.y.rounded())
            let port = t.view.map(AX.rect), here = x.box.offsetBy(dx: shift.x, dy: shift.y), part = port.map { here.insetBy(dx: 0, dy: -1).intersection($0) } ?? here
            let mid = part.isNull ? CGPoint(x: here.midX, y: here.midY) : CGPoint(x: part.midX, y: part.midY)
            var seen = port == nil ? w.insetBy(dx: -30, dy: -30).contains(mid) : !part.isNull, found = false
            for e in on {
                guard let b = e[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { continue }
                if (e[kCGWindowNumber as String] as? CGWindowID) == t.id { found = true; break }
                if (e[kCGWindowOwnerPID as String] as? pid_t) != getpid(), (e[kCGWindowLayer as String] as? Int) == 0, ((e[kCGWindowAlpha as String] as? Double) ?? 1) > 0.9, f.contains(mid) { seen = false }
            }
            return (x.id, (shift, seen && (found || t.id == 0), loose, window, port))
        }
    }

    // MARK: for the one who draws

    /// Tests only: where every stroke stands now, on the screen.
    var places: [[String: Any]] { sheets.flatMap { s in s.figures.map { x in let r = x.r.offsetBy(dx: s.shift.x, dy: s.shift.y); return ["name": x.f.names.joined(separator: "/"), "text": x.f.words?.s ?? "", "at": [r.minX, r.minY, r.width, r.height].map { Double($0) }, "shift": [Double(s.shift.x), Double(s.shift.y)], "item": s.tie?.item.map { AX.str($0, kAXRoleAttribute) + "「" + [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].map { k in AX.str(s.tie!.item!, k) }.first { !$0.isEmpty }.map { $0.clipped(20) }.debugDescription + "」" } ?? "", "seen": s.seen] } } }
    /// What is on show, in a line, so that it can be added to or taken away.
    var said: String {
        sheets.filter { !$0.figures.isEmpty }.map { s in
            var ids: [String] = []; for n in s.figures.flatMap(\.f.names) where !ids.contains(n) { ids.append(n) }
            let words = s.figures.compactMap(\.f.words?.s)
            return (s.kind == .screen ? "屏幕正中的纸" : s.kind == .part ? "截图里的一块纸" : "盖在截图上") + " \(s.figures.count) 笔" + (ids.isEmpty ? "" : "（" + ids.prefix(24).joined(separator: "、") + "）") + (words.isEmpty ? "" : "，写着：" + words.prefix(8).map { $0.clipped(16) }.joined(separator: "、"))
        }.joined(separator: "；")
    }
    /// The last sheet by itself, for whoever drew it to look over: a plain ground, darker beyond the edge of the paper.
    func paper() -> Data? {
        guard let s = sheets.filter({ $0.kind != .over && !$0.figures.isEmpty }).max(by: { ($0.figures.last?.block ?? 0) < ($1.figures.last?.block ?? 0) }) else { return nil }
        let page = s.svg.view.applying(s.svg.base), all = page.insetBy(dx: -page.width * 0.06, dy: -page.height * 0.06), k = min(1.4, 1100 / max(all.width, all.height)), o = panes[s.pane].frame.origin
        guard page.width > 10, let c = CGContext(data: nil, width: Int(all.width * k), height: Int(all.height * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(gray: 0.62, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: all.width * k, height: all.height * k))
        c.translateBy(x: 0, y: all.height * k); c.scaleBy(x: k, y: -k); c.translateBy(x: -all.minX, y: -all.minY)
        c.setFillColor(gray: 0.84, alpha: 1); c.fill(page)
        c.translateBy(x: o.x, y: o.y); Self.paint(s.under, c); Self.paint(s.over, c)
        return c.makeImage().flatMap { LiveView.jpeg(CIImage(cgImage: $0)) }
    }
    /// What can be seen on the papers, as one number. Names do not count: the same shapes under new names are the same picture.
    var face: Int? { let l = parts; return l.isEmpty ? nil : l.map(\.look).hashValue }
    /// What the papers cover, the way windows are placed: counted from the bottom of the first screen.
    var covering: [CGRect] {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return sheets.filter { !$0.figures.isEmpty }.flatMap { s -> [CGRect] in
            let o = panes[s.pane].frame.origin
            func up(_ r: CGRect) -> CGRect { CGRect(x: r.minX + s.shift.x + o.x, y: h - r.maxY - s.shift.y - o.y, width: r.width, height: r.height) }
            // A line under words is there for the words: they count as well.
            if s.kind == .over { return s.figures.map { f in up(CGRect(x: f.r.minX, y: f.r.minY - (f.r.height < 14 ? 20 : 0), width: f.r.width, height: f.r.height + (f.r.height < 14 ? 20 : 0))) } }
            let r = s.figures.reduce(CGRect.null) { $0.union($1.r) }
            return r.isNull ? [] : [up(r)]
        }
    }
    /// Each stroke on the papers by the name of the part it belongs to, and what it looks like.
    var parts: [(name: String, look: Int)] {
        sheets.filter { $0.kind != .over }.flatMap { $0.figures }.map { x in
            var h = Hasher(); func put(_ v: CGFloat) { h.combine(Int((v * 2).rounded())) }
            x.f.path?.applyWithBlock { p in
                h.combine(p.pointee.type.rawValue); let n = [CGPathElementType.moveToPoint: 1, .addLineToPoint: 1, .addQuadCurveToPoint: 2, .addCurveToPoint: 3][p.pointee.type] ?? 0
                for i in 0..<n { put(p.pointee.points[i].x); put(p.pointee.points[i].y) }
            }
            for c in [x.f.fill, x.f.stroke] { h.combine(c?.components?.map { Int($0 * 255) }) }
            if let w = x.f.words { h.combine(w.s); put(w.at.x); put(w.at.y); put(w.size) }
            put(x.f.width); return (x.f.names.first ?? "", h.finalize())
        }
    }
    /// The parts that stand there exactly as they did.
    func untouched(_ was: [(name: String, look: Int)]) -> [String] {
        let now = Set(parts.map(\.look)); var out: [String] = [], gone = Set<String>()
        for p in was where !now.contains(p.look) { gone.insert(p.name) }
        for p in was where !p.name.isEmpty && !gone.contains(p.name) && !out.contains(p.name) { out.append(p.name) }
        return out
    }
    var turns: Int { block }
    /// Older parts that now lie almost wholly beneath what has been drawn since.
    func covered(since b: Int) -> [String] {
        var all: [String: (n: Int, hid: Int)] = [:], order: [String] = []
        for s in sheets where s.kind != .over { for (i, e) in s.figures.enumerated() where e.block <= b {
            guard let name = e.f.names.first, !e.r.isNull else { continue }
            let over = s.figures[(i + 1)...].filter { x in x.block > b && x.f.path != nil && (x.f.fill?.alpha ?? 0) > 0.9 && x.f.opacity > 0.9 && x.r.intersects(e.r) }
            let line = e.f.path.map { e.f.fill == nil ? $0.copy(strokingWithWidth: max(3, e.f.width), lineCap: .round, lineJoin: .round, miterLimit: 4) : $0 }
            var n = 0, hid = 0
            for a in 0..<9 { for c in 0..<9 {
                let p = CGPoint(x: e.r.minX + e.r.width * (Double(a) + 0.5) / 9, y: e.r.minY + e.r.height * (Double(c) + 0.5) / 9)
                guard line?.contains(p) ?? true else { continue }
                n += 1; if over.contains(where: { $0.f.path!.contains(p) }) { hid += 1 }
            } }
            if all[name] == nil { order.append(name) }
            let o = all[name] ?? (0, 0); all[name] = (o.n + n, o.hid + hid)
        } }
        return order.filter { let o = all[$0]!; return o.n > 0 && Double(o.hid) >= Double(o.n) * 0.7 }
    }
    /// Two pictures next to each other: before and after.
    static func beside(_ a: Data, _ b: Data) -> Data? {
        guard let x = CIImage(data: a), let y = CIImage(data: b) else { return nil }
        let gap = 24.0, w = x.extent.width + gap + y.extent.width, h = max(x.extent.height, y.extent.height)
        return LiveView.jpeg(x.composited(over: y.transformed(by: CGAffineTransform(translationX: x.extent.width + gap, y: 0))).composited(over: CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))))
    }
    /// Whether the last sheet was drawn on during the request in hand.
    var recent: Bool { sheets.contains { $0.kind != .over && $0.task == task && !$0.figures.isEmpty } }
    /// The picture as the person sees it, with the drawing on top; nil when nothing drawn lies there.
    func over(_ jpeg: Data, crop: CGRect) -> Data? {
        let l = sheets.filter { !$0.figures.isEmpty && $0.box.offsetBy(dx: $0.shift.x, dy: $0.shift.y).intersects(crop) }
        guard !l.isEmpty, crop.width > 0, let src = CGImageSourceCreateWithData(jpeg as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let c = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let W = CGFloat(img.width), H = CGFloat(img.height)
        c.interpolationQuality = .high; c.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
        // From here on points from the top left, like everything else.
        c.translateBy(x: 0, y: H); c.scaleBy(x: W / crop.width, y: -H / crop.height); c.translateBy(x: -crop.minX, y: -crop.minY)
        for s in l { let o = panes[s.pane].frame.origin; c.saveGState(); c.translateBy(x: o.x + s.shift.x, y: o.y + s.shift.y); if let m = s.root.mask { c.clip(to: m.frame) }; c.concatenate(s.fit); Self.paint(s.under, c); Self.paint(s.over, c); c.restoreGState() }
        return c.makeImage().flatMap { LiveView.jpeg(CIImage(cgImage: $0)) }
    }
    /// Layers do not all know how to draw themselves into a picture that counts from the top, so it is done here.
    private static func paint(_ l: CALayer, _ c: CGContext) {
        c.saveGState(); defer { c.restoreGState() }
        c.setAlpha(CGFloat(l.opacity))
        if let s = l as? CAShapeLayer, let p = s.path {
            if let f = s.fillColor { c.addPath(p); c.setFillColor(f); c.fillPath(using: s.fillRule == .evenOdd ? .evenOdd : .winding) }
            if let k = s.strokeColor, s.lineWidth > 0 {
                c.setStrokeColor(k); c.setLineWidth(s.lineWidth); c.setLineCap(s.lineCap == .round ? .round : .butt); c.setLineJoin(s.lineJoin == .round ? .round : .miter)
                if let d = s.lineDashPattern { c.setLineDash(phase: 0, lengths: d.map { CGFloat(truncating: $0) }) }
                var q = p
                if s.strokeStart > 0 || s.strokeEnd < 1 { let all = p.length, a = all * s.strokeStart, b = all * (s.strokeEnd - s.strokeStart); q = p.copy(dashingWithPhase: 0, lengths: a > 0 ? [0.01, a, b, 1e6] : [b, 1e6]) }
                c.addPath(q); c.strokePath()
            }
        } else if let any = l.contents, CFGetTypeID(any as CFTypeRef) == CGImage.typeID {
            let i = any as! CGImage, a = l.affineTransform(), b = l.bounds
            c.translateBy(x: l.position.x, y: l.position.y); c.concatenate(a); c.translateBy(x: -b.width * l.anchorPoint.x, y: -b.height * l.anchorPoint.y)
            c.translateBy(x: 0, y: b.height); c.scaleBy(x: 1, y: -1); c.draw(i, in: CGRect(origin: .zero, size: b.size)); return
        }
        for k in l.sublayers ?? [] { paint(k, c) }
    }
}

extension Figure { func named(_ n: String) -> Figure { var f = self; f.names = [n]; return f } }

extension CGPath {
    /// Something with an inside: a box, a circle.
    var isShape: Bool { var ends = false; applyWithBlock { if $0.pointee.type == .closeSubpath { ends = true } }; return ends }
    /// From one point to another and nothing more.
    var straight: Bool { var n = 0, plain = true; applyWithBlock { n += 1; if $0.pointee.type != .moveToPoint, $0.pointee.type != .addLineToPoint { plain = false } }; return plain && n == 2 }
    var length: CGFloat {
        var sum: CGFloat = 0, p = CGPoint.zero, start = CGPoint.zero
        func go(_ q: CGPoint) { sum += hypot(q.x - p.x, q.y - p.y); p = q }
        applyWithBlock { e in
            let v = e.pointee.points
            switch e.pointee.type {
            case .moveToPoint: p = v[0]; start = p
            case .addLineToPoint: go(v[0])
            // Close enough: halfway between the straight way and the way round by the handles.
            case .addQuadCurveToPoint: let a = p; let round = hypot(v[0].x - a.x, v[0].y - a.y) + hypot(v[1].x - v[0].x, v[1].y - v[0].y); let direct = hypot(v[1].x - a.x, v[1].y - a.y); sum += (round + direct) / 2; p = v[1]
            case .addCurveToPoint: let a = p; let round = hypot(v[0].x - a.x, v[0].y - a.y) + hypot(v[1].x - v[0].x, v[1].y - v[0].y) + hypot(v[2].x - v[1].x, v[2].y - v[1].y); let direct = hypot(v[2].x - a.x, v[2].y - a.y); sum += (round + direct) / 2; p = v[2]
            case .closeSubpath: go(start)
            @unknown default: break
            }
        }
        return sum
    }
}
