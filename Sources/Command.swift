import CoreGraphics
import Foundation

/// Something to wait for: words that appear or go, or a number in some part of the picture.
enum Watch: Equatable { case text(String); case gone(String); case number(CGRect, String, Double) }
enum Place: Equatable { case elem(Int); case at(Double, Double); case cell(String, Int, Int); case text(String); case beside(String, String) }

extension Place { var byWords: Bool { switch self { case .text, .beside: return true; default: return false } } }

enum Command: Equatable {
    case click(Place, count: Int, right: Bool)
    case set(Int, String)
    case pick(Int, String)
    case type(String)
    case key([String])
    case hold(String, Int)
    case scroll(Place?, dx: Int, dy: Int)
    case path([[Double]])
    case drag(Place, Place)
    /// From one place by so much, in thousandths of the picture.
    case pull(Place, dx: Double, dy: Double)
    case slide(Place, Double)
    case open(String)
    case window(String)
    /// One open tab, by its title.
    case shut(String)
    case menu([String])
    case menus([String])
    case wait(Int)
    /// Stays put for the whole of it, for the person to look.
    case stay(Int)
    case waitText(String)
    /// Until the person has done the step shown to them.
    case waitUser
    /// Until one of these holds, watched on this Mac alone; `every` so many seconds something may be done, such as loading the page again.
    case waitUntil([Watch], every: Double, act: String?)
    case look(desktop: Bool)
    case screen(Int)
    case find(String)
    /// All the words of the page, also those off screen; long ones come in parts.
    case read(Int)
    case front
    /// Left, top, width, height, in thousandths of the picture.
    case zoom([Double])
    case place(String, Int?)
    case keep(String)
    case grid(String, rows: Int, cols: Int, [Double])
    case see(String)
    /// Stop and have this worked out before going on.
    case think(String)
    /// A few lines of JavaScript to work something out.
    case js(String)
    case use(Place, Place)
    case memo(String)
    case plan([String])
    case tick([Int])
    /// Take up an unfinished matter by its number, or let it be for good.
    case resume(Int?, off: Bool)
    /// Look something up in what is kept of earlier work: a matter, one round of it, or whatever holds these words.
    case recall(Int?, round: Int?, String, part: Int)
    case note(String)
    case remember(String)
    case forget(String)
    /// A word that was misheard, as it is written, and what was heard instead.
    case word(String, String?)
    case unword(String)
    /// Only in reply to something said during a task: do this first, then go back.
    case interrupt
    /// Also only there: he is putting right what was misunderstood. The request as it should have been.
    case instead(String)
    /// And: he wants all of it stopped.
    case halt
    /// Remember what is at this spot, by a name.
    case shape(String, Place, Double?)
    /// A reflex, as written; its own parser reads it.
    case reflex(String)
    case unreflex(String?)
    /// Button 0 left, 1 right, 2 middle.
    case tap(Place, button: Int, count: Int, ms: Int)
    case hover(Place, Int)
    /// With these modifier keys held down meanwhile.
    indirect case with(String, Command)
    case together([String], Int)
    case press([String])
    case release([String])
    case grab(Place)
    case letGo(Place?)
    case point(Place, String)
    /// A sheet on the screen itself: over the picture, on part of it, or one of its own in the middle. Then its strokes, one by one.
    case sheet(Ink.Kind?, [Double]?)
    case ink(String)
    case clear([String])
    /// How large Dive's own words are.
    case letters(Double)
    case say(String)
    case show([String])
    case ask(String)
    case done(String)
    case ignore

    /// May run while the person is still talking: things easily undone, aimed at something with a name.
    /// Return, menus, drawing and bare coordinates wait for the end of the sentence.
    var live: Bool {
        switch self {
        case .click(let p, _, let right): switch p { case .elem, .text, .beside: return !right; default: return false }
        case .key(let k): return k.allSatisfy { ["tab", "esc", "escape", "up", "down", "left", "right", "pageup", "pagedown", "home", "end"].contains($0.lowercased()) }
        case .set, .pick, .scroll, .find, .read, .front, .zoom, .place, .wait, .waitText, .waitUntil, .see, .plan, .tick, .note, .memo, .word, .resume, .recall, .grid, .point, .sheet, .ink, .clear, .letters: return true
        case .type(let t): return !t.contains("\n")
        default: return false
        }
    }
    /// Can be decided before the screen it will act on is there: nothing in it refers to numbers or spots of an earlier picture.
    var portable: Bool {
        func ok(_ p: Place) -> Bool { p.byWords }
        switch self {
        case .click(let p, _, _), .slide(let p, _): return ok(p)
        case .drag(let a, let b): return ok(a) && ok(b)
        case .scroll(let p, _, _): return p.map(ok) ?? true
        case .open, .window, .key, .type, .find, .read, .menu, .front, .wait, .waitText, .note, .see: return true
        default: return false
        }
    }
    var inky: Bool { switch self { case .sheet, .ink: return true; default: return false } }
    var ends: Bool { switch self { case .ask, .done, .ignore: return true; default: return false } }
    /// May run at a pause, before it is certain that the sentence is over.
    var early: Bool { switch self { case .open, .window, .look, .screen, .menus: return true; default: return false } }
}

enum ParseResult: Equatable { case command(Command); case blank; case bad(String) }

/// One command per line, so each can run the moment its line is complete.
enum Parser {
    /// Convention of the model in use, and the size of the picture it is looking at.
    static var space = Space.milli
    static var size = CGSize(width: 1000, height: 1000)

    /// A model now and then slips into pixels, sometimes on one axis only. Values past 1000 give it away; the whole axis is then rescaled.
    static func tame(_ xy: [Double]) -> [Double] {
        guard space == .milli else { return stride(from: 0, to: xy.count - 1, by: 2).flatMap { i -> [Double] in let (x, y) = space.decode(xy[i], xy[i + 1], size); return [x, y] } }
        var out = xy
        for axis in 0...1 {
            let ix = stride(from: axis, to: xy.count, by: 2), full = axis == 0 ? size.width : size.height
            if ix.contains(where: { xy[$0] > 1000 }), full > 1000, ix.allSatisfy({ xy[$0] <= full + 2 }) { for i in ix { out[i] = min(1000, xy[i] / full * 1000) } }
        }
        return out
    }
    private static let pixels = "这条没有执行：横坐标超过了 1000，说明写成了像素。坐标一律用 0 到 1000，横的竖的全部重新写"
    /// Sideways in pixels, and the picture is under 1000 tall: whether the other axis slipped too cannot be told, so it is sent back.
    static func slip(_ xy: [Double]) -> Bool {
        guard space == .milli, size.height <= 1000, size.width > 1000, xy.count >= 2 else { return false }
        return stride(from: 0, to: xy.count, by: 2).contains { xy[$0] > 1000 && xy[$0] <= size.width + 2 }
    }
    /// wait until "下载完成" or "失败" / gone "缺货" / number 600 200 200 80 <= 5000 [every 60 key cmd+r]
    static func vigil(_ a: [Token], _ line: String) -> ParseResult {
        var l: [Watch] = [], every = 0.0, act: String?, k = 0
        let how = "写法：wait until \"下载完成\" or \"失败\"，或 gone \"缺货\"，或 number 左 上 宽 高 <= 5000；要刷新就在后面加 every 60 key cmd+r"
        while k < a.count {
            let t = a[k].text.lowercased()
            if a[k].quoted || !["or", "text", "gone", "number", "every", "and", "或"].contains(t) { guard a[k].text.count >= 1 else { return .bad(how) }; l.append(.text(a[k].text)); k += 1; continue }
            switch t {
            case "gone": guard k + 1 < a.count, !a[k + 1].text.isEmpty else { return .bad(how) }; l.append(.gone(a[k + 1].text)); k += 2
            case "number":
                let n = (1...4).compactMap { k + $0 < a.count ? Double(a[k + $0].text) : nil }
                guard n.count == 4, k + 6 < a.count, [">=", "<=", ">", "<", "="].contains(a[k + 5].text), let v = Double(a[k + 6].text.replacingOccurrences(of: ",", with: "")) else { return .bad(how) }
                l.append(.number(CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), a[k + 5].text, v)); k += 7
            case "every":
                guard k + 1 < a.count, let v = Double(a[k + 1].text) else { return .bad(how) }; every = max(20, v)
                guard let r = line.range(of: #"\bevery\s+[\d.]+\s*(s|秒)?\s*(do\s+)?"#, options: [.regularExpression, .caseInsensitive, .backwards]) else { return .bad(how) }
                let x = line[r.upperBound...].trimmingCharacters(in: .whitespaces); act = x.isEmpty ? "key cmd+r" : x; k = a.count
            default: k += 1
            }
        }
        return l.isEmpty ? .bad(how) : .command(.waitUntil(l, every: every, act: act))
    }
    static let verbs: Set<String> = ["stay", "halt", "instead", "word", "click", "double", "right", "set", "pick", "type", "key", "hold", "scroll", "path", "open", "window", "shut", "menu", "menus", "wait", "look", "find", "read", "zoom", "drag", "slide", "point", "sheet", "ink", "size", "clear", "say", "show", "ask", "done", "keep", "plan", "tick", "note", "grid", "see", "use", "memo", "place", "front", "resume", "recall", "remember", "forget", "ignore", "shape", "reflex", "middle", "long", "move", "down", "up", "think", "js"]
    static func parse(_ raw: String, lenient: Bool = false) -> ParseResult {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s.hasPrefix("```") || s.hasPrefix("//") || s.hasPrefix("<") { return .blank }
        // An element is kept as it was written, quotes and all.
        if s.hasPrefix("ink <") { return .command(.ink(String(s.dropFirst(4)))) }
        s = s.replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
        while let c = s.first, "`-*•> ".contains(c) { s.removeFirst() }
        if let m = s.range(of: #"^\d+[\.\)、]\s*"#, options: .regularExpression) { s.removeSubrange(m) }
        while s.hasSuffix("`") { s.removeLast() }
        guard var t = tokens(s), let head = t.first else { return .bad("引号不完整：\(raw.clipped(60))") }
        // "click #3 with cmd+shift": the same thing, with those keys held.
        if t.count >= 4 || t.count == 3 && head.text.lowercased() != "type", ["click", "double", "right", "middle", "long", "drag", "scroll", "path", "move"].contains(head.text.lowercased()), !t[t.count - 2].quoted, t[t.count - 2].text.lowercased() == "with", Input.flags(t[t.count - 1].text) != nil {
            let m = t[t.count - 1].text; t.removeLast(2)
            if let r = s.range(of: #"\s+with\s+\S+\s*$"#, options: [.regularExpression, .caseInsensitive]) { if case .command(let c) = parse(String(s[..<r.lowerBound]), lenient: lenient) { return .command(.with(m, c)) } }
            return .bad("这条没有执行：\(raw.clipped(60))")
        }
        let verb = head.text.lowercased(), a = Array(t.dropFirst())
        func bad() -> ParseResult {
            let big = a.compactMap { num($0.text) }.contains { $0 > 1000 }
            if slip(a.filter { !$0.quoted }.flatMap { $0.text.split(whereSeparator: { ",|".contains($0) }).compactMap { Double($0) } }) { return .bad(pixels) }
            let known = ["stay", "click", "double", "right", "set", "pick", "type", "key", "hold", "scroll", "path", "open", "window", "shut", "menu", "wait", "look", "find", "read", "drag", "slide", "point", "say", "show", "ask", "done", "keep", "plan", "tick", "note", "grid", "see", "use", "memo", "recall", "place", "front", "shape", "reflex", "middle", "long", "move", "down", "up"].contains(verb)
            return .bad("这条没有执行：\(raw.clipped(60))。" + (big ? "坐标超出了 0 到 1000 的范围" : known ? "\(verb) 的写法不对，照说明里的格式写" : "没有 \(verb) 这个命令"))
        }
        func place(_ i: Int) -> (Place, Int)? {
            guard i < a.count else { return nil }
            if !lenient, slip(a[i...].prefix(2).compactMap { num($0.text) }) { return nil }
            // A quoted target is named by the words on it; the exact spot is found on this Mac.
            if a[i].quoted {
                guard !a[i].text.isEmpty else { return nil }
                // "详情" near "云帆 P27K": which one of several, told by what stands next to it.
                if i + 2 < a.count, ["near", "beside", "旁边", "附近", "靠近"].contains(a[i + 1].text.lowercased()) { return (.beside(a[i].text, a[i + 2].text), i + 3) }
                if i + 1 < a.count, !a[i + 1].quoted, let c = a[i + 1].text.first, "（(".contains(c) {
                    var j = i + 1, hint = ""
                    while j < a.count { hint += a[j].text; j += 1; if let e = a[j - 1].text.last, "）)".contains(e) { break } }
                    hint = hint.trimmingCharacters(in: CharacterSet(charactersIn: "（）()"))
                    if !hint.isEmpty { return (.beside(a[i].text, hint), j) }
                }
                return (.text(a[i].text), i + 1)
            }
            // 草地:1:3 — row and column of a board the model has outlined; the arithmetic is done here.
            let c = a[i].text.replacingOccurrences(of: "：", with: ":").split(separator: ":").map(String.init)
            if c.count == 3, let r = Int(c[1]), let k = Int(c[2]), r > 0, k > 0 { return (.cell(c[0], r, k), i + 1) }
            if a[i].text.hasPrefix("#"), let n = Int(a[i].text.dropFirst()) { return (.elem(n), i + 1) }
            if i + 1 < a.count, let x0 = num(a[i].text), let y0 = num(a[i + 1].text) {
                let q = lenient ? [1, 1] : tame([x0, y0])
                if ok(q[0]), ok(q[1]) { return (.at(q[0], q[1]), i + 2) }
            }
            let p = a[i].text.split(separator: ",").compactMap { Double($0) }
            if p.count == 2 { let q = lenient ? [1, 1] : tame(p); if ok(q[0]), ok(q[1]) { return (.at(q[0], q[1]), i + 1) } }
            return nil
        }
        switch verb {
        case "click", "double", "right", "press" where !a.isEmpty && (a[0].text.hasPrefix("#") || num(a[0].text) != nil):
            guard let (p, n) = place(0) else { return bad() }
            var c = verb == "double" ? 2 : 1
            if n < a.count, let k = Int(a[n].text.replacingOccurrences(of: "x", with: "")), (1...30).contains(k) { c = k }
            return .command(.click(p, count: c, right: verb == "right"))
        case "set":
            guard a.count >= 2, a[0].text.hasPrefix("#"), let n = Int(a[0].text.dropFirst()) else { return bad() }
            return .command(.set(n, a[1...].map(\.text).joined(separator: " ")))
        case "pick", "select":
            guard a.count >= 2, a[0].text.hasPrefix("#"), let n = Int(a[0].text.dropFirst()) else { return bad() }
            return .command(.pick(n, a[1...].map(\.text).joined(separator: " ")))
        case "type":
            guard let f = a.first else { return bad() }
            if f.text.hasPrefix("#"), !f.quoted, let n = Int(f.text.dropFirst()), a.count >= 2 { return .command(.set(n, a[1...].map(\.text).joined(separator: " "))) }
            return .command(.type(a.map(\.text).joined(separator: " ")))
        case "key", "keys", "press", "hotkey":
            let k = a.map(\.text)
            guard !k.isEmpty, k.count <= 60, k.allSatisfy({ Input.chord($0) != nil }) else { return bad() }
            return .command(.key(k))
        case "hold":
            if a.count > 2, let ms = Int(a[a.count - 1].text), (20...8000).contains(ms), a.dropLast().allSatisfy({ Input.known($0.text) }) { return .command(.together(a.dropLast().map(\.text), ms)) }
            guard a.count == 2, Input.chord(a[0].text) != nil, let ms = Int(a[1].text), (20...5000).contains(ms) else { return bad() }
            return .command(.hold(a[0].text, ms))
        case "scroll":
            var i = 0
            var p: Place?
            if let (q, n) = place(0) { p = q; i = n }
            guard i < a.count else { return bad() }
            let amt = (i + 1 < a.count ? Int(a[i + 1].text) : nil) ?? 5
            let px = max(1, min(40, abs(amt))) * 90
            switch a[i].text.lowercased() {
            case "down": return .command(.scroll(p, dx: 0, dy: -px))
            case "up": return .command(.scroll(p, dx: 0, dy: px))
            case "left": return .command(.scroll(p, dx: px, dy: 0))
            case "right": return .command(.scroll(p, dx: -px, dy: 0))
            default: return bad()
            }
        case "slide", "slider":
            guard let (p, n) = place(0), n < a.count, let v = Double(a[n].text.trimmingCharacters(in: CharacterSet(charactersIn: "%％"))), (0...100).contains(v) else { return bad() }
            return .command(.slide(p, v))
        case "drag" where a.filter({ num($0.text) != nil || $0.text == "|" }).count != a.count || a.count == 4:
            guard let (p, n) = place(0), n < a.count else { return bad() }
            if a[n].text.lowercased() == "by" {
                guard n + 2 < a.count, let x = num(a[n + 1].text), let y = num(a[n + 2].text), abs(x) <= 1000, abs(y) <= 1000 else { return bad() }
                return .command(.pull(p, dx: x, dy: y))
            }
            let k = ["to", "到", "->", "→"].contains(a[n].text.lowercased()) ? n + 1 : n
            guard let (q, _) = place(k) else { return bad() }
            return .command(.drag(p, q))
        case "drag", "path", "draw":
            // Several strokes can share one line, separated by "|".
            var strokes: [[Double]] = [[]]
            for x in a {
                if x.text == "|" { strokes.append([]); continue }
                for part in x.text.split(whereSeparator: { ",()[]".contains($0) }) {
                    guard let v = Double(part) else { return bad() }
                    strokes[strokes.count - 1].append(v)
                }
            }
            strokes = strokes.filter { !$0.isEmpty }
            guard !strokes.isEmpty, strokes.allSatisfy({ $0.count >= 4 && $0.count % 2 == 0 }) else { return bad() }
            if strokes.contains(where: slip) { return .bad(pixels) }
            strokes = strokes.map(tame)
            guard strokes.allSatisfy({ $0.allSatisfy(ok) }) else { return bad() }
            return .command(.path(strokes))
        case "open", "launch":
            var n = a.map(\.text).joined(separator: " ")
            // open "open "Name"": the word written twice.
            if n.hasPrefix("open "), n.count > 6 { n = n.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: "\"\\ ")) }
            return n.isEmpty ? bad() : .command(.open(n))
        case "shut", "close":
            let n = a.map(\.text).joined(separator: " ")
            return n.isEmpty ? bad() : .command(.shut(n))
        case "window", "switch":
            let n = a.map(\.text).joined(separator: " ")
            return n.isEmpty ? bad() : .command(.window(n))
        case "menu":
            let p = a.flatMap { $0.text.components(separatedBy: ">") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return .command(p.count >= 2 ? .menu(p) : .menus(p))
        case "menus": return .command(.menus(a.map(\.text)))
        case "stay":
            guard let f = a.first, let n = Double(f.text) else { return bad() }
            return .command(.stay(max(200, min(60_000, Int(n < 61 ? n * 1000 : n)))))
        case "wait", "sleep":
            guard let f = a.first else { return .command(.wait(500)) }
            // "until" is easily left out; what follows says well enough what is meant.
            if !f.quoted, f.text.lowercased() == "until" { return Self.vigil(Array(a.dropFirst()), s) }
            if !f.quoted && ["gone", "text", "number"].contains(f.text.lowercased()) || f.quoted && a.dropFirst().contains(where: { !$0.quoted && ["or", "或", "every"].contains($0.text.lowercased()) }) { return Self.vigil(a, s) }
            if !f.quoted, ["user", "me", "person", "用户", "主人"].contains(f.text.lowercased()) { return .command(.waitUser) }
            if let n = Double(f.text), !f.quoted { return .command(.wait(max(50, min(10_000, Int(n < 20 ? n * 1000 : n))))) }
            return .command(.waitText(a.last!.text))
        case "read": return .command(.read(max(1, a.compactMap { Int($0.text) }.first ?? 1)))
        case "find", "goto": return a.isEmpty ? bad() : .command(.find(a.map(\.text).joined(separator: " ")))
        case "look", "observe", "screenshot":
            if a.count >= 2, let n = Int(a[a.count - 1].text.filter(\.isNumber)) { return .command(.screen(n)) }
            return .command(.look(desktop: a.contains { $0.text.lowercased().hasPrefix("desk") || $0.text == "桌面" }))
        case "point", "highlight":
            guard let (p, n) = place(0) else { return bad() }
            return .command(.point(p, a.dropFirst(n).map(\.text).joined(separator: " ")))
        case "front": return .command(.front)
        case "zoom", "inspect":
            let v = a.compactMap { num($0.text) }
            if slip(v) { return .bad(pixels) }
            guard v.count == 4, v.allSatisfy(ok), v[2] >= 10, v[3] >= 10 else { return bad() }
            return .command(.zoom([v[0], v[1], min(v[2], 1000 - v[0]), min(v[3], 1000 - v[1])]))
        case "place":
            guard let f = a.first?.text.lowercased(), ["left", "right", "top", "bottom", "full", "center"].contains(f) else { return bad() }
            return .command(.place(f, a.dropFirst().compactMap { Int($0.text.filter(\.isNumber)) }.first))
        case "keep": return .command(.keep(a.map(\.text).joined(separator: " ")))
        case "grid":
            guard a.count == 7, let r = Int(a[1].text), let c = Int(a[2].text), (1...60).contains(r), (1...60).contains(c) else { return bad() }
            let v = a[3...].compactMap { Double($0.text) }
            guard v.count == 4 else { return bad() }
            if slip(v) { return .bad(pixels) }
            let g = tame(v), (x0, y0, x1, y1) = (g[0], g[1], g[2], g[3])
            guard g.allSatisfy(ok) else { return .bad("grid 的四个边界要在 0 到 1000 之间，现在是 \(v.map { String(Int($0)) }.joined(separator: " "))") }
            guard x1 - x0 > 20, y1 - y0 > 20 else { return .bad("grid 的顺序是 名字 行数 列数 左 上 右 下，右要大于左，下要大于上") }
            return .command(.grid(a[0].text, rows: r, cols: c, [x0, y0, x1, y1]))
        case "js": guard let d = a.first.flatMap({ Data(base64Encoded: $0.text) }), let t = String(data: d, encoding: .utf8), !t.isEmpty else { return .bad("代码要写在 ```js 和 ``` 之间，单独成行") }; return .command(.js(t))
        case "think": return .command(.think(a.isEmpty ? "下一步怎么走" : a.map(\.text).joined(separator: " ")))
        case "see": return a.isEmpty ? .blank : .command(.see(a.map(\.text).joined(separator: " ")))
        case "use":
            guard let (p, n) = place(0), let (q, _) = place(n) else { return bad() }
            return .command(.use(p, q))
        case "memo": return a.isEmpty ? bad() : .command(.memo(a.map(\.text).joined(separator: " ")))
        case "plan":
            // Accept both separate quotes and one quoted string split by semicolons.
            let l = (a.count == 1 ? a[0].text.components(separatedBy: CharacterSet(charactersIn: ";；\n")) : a.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != ";" }
            return l.isEmpty ? bad() : .command(.plan(l))
        case "resume": return .command(.resume(a.compactMap { Int($0.text.filter(\.isNumber)) }.first, off: a.contains { $0.text.lowercased() == "off" }))
        case "recall":
            // 7, 7:12, 7:12 2, "words", 7 "words"
            var id: Int?, round: Int?, part = 1, words: [String] = []
            for (i, x) in a.enumerated() {
                let t = x.text.replacingOccurrences(of: "：", with: ":"), n = t.replacingOccurrences(of: "号", with: "").split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
                if i == 0, n.count <= 2, let k = n[0], !x.quoted || n.count == 2 { id = k; round = n.count == 2 ? n[1] : nil } else if !x.quoted, let k = Int(t) { part = k } else if !t.isEmpty { words.append(t) }
            }
            return id == nil && words.isEmpty ? bad() : .command(.recall(id, round: round, words.joined(separator: " "), part: part))
        case "tick":
            let l = a.compactMap { Int($0.text.filter(\.isNumber)) }
            return l.isEmpty ? bad() : .command(.tick(l))
        case "note": return a.isEmpty ? bad() : .command(.note(a.map(\.text).joined(separator: " ")))
        case "remember": return a.isEmpty ? bad() : .command(.remember(a.map(\.text).joined(separator: " ")))
        case "word":
            guard let f = a.first else { return bad() }
            if !f.quoted, f.text == "off" { return a.count > 1 ? .command(.unword(a[1].text)) : bad() }
            return .command(.word(f.text, a.count > 1 ? a[1].text : nil))
        case "forget": return a.isEmpty ? bad() : .command(.forget(a.map(\.text).joined(separator: " ")))
        case "interrupt": return .command(.interrupt)
        case "halt": return .command(.halt)
        case "instead": return a.isEmpty ? .bad("instead 后面写改正后的完整要求") : .command(.instead(a.map(\.text).joined(separator: " ")))
        case "shape", "pattern":
            guard let f = a.first, a.count >= 2, let (p, n) = place(1) else { return bad() }
            return .command(.shape(f.text, p, n < a.count ? num(a[n].text) : nil))
        case "reflex":
            if a.first?.text.lowercased() == "off", a.first?.quoted == false { return .command(.unreflex(a.count > 1 ? a[1].text : nil)) }
            let r = Nerve.parse(s); return r.0 == nil ? .bad("这条没有执行：\(raw.clipped(70))。\(r.1)") : .command(.reflex(s))
        case "middle": guard let (p, _) = place(0) else { return bad() }; return .command(.tap(p, button: 2, count: 1, ms: 24))
        case "long": guard let (p, n) = place(0) else { return bad() }; return .command(.tap(p, button: 0, count: 1, ms: max(200, min(8000, n < a.count ? Int(num(a[n].text) ?? 800) : 800))))
        case "move", "hover": guard let (p, n) = place(0) else { return bad() }; return .command(.hover(p, max(0, min(5000, n < a.count ? Int(num(a[n].text) ?? 350) : 350))))
        case "down", "up":
            if a.first?.text.lowercased() == "mouse" { if verb == "down" { guard let (p, _) = place(1) else { return bad() }; return .command(.grab(p)) }; return .command(.letGo(place(1)?.0)) }
            let k = a.map(\.text); guard k.count <= 6, k.allSatisfy({ Input.known($0) }), verb == "up" || !k.isEmpty else { return bad() }
            return .command(verb == "down" ? .press(k) : .release(k))
        case "clear", "erase", "wipe": let n = a.map(\.text).filter { !$0.isEmpty }; return .command(.clear(n.contains { x in ["all", "全部", "所有"].contains { x.lowercased().hasPrefix($0) } } ? [] : n))
        case "sheet":
            if a.first?.text == "end" { return .command(.ink("")) }
            let v = a.compactMap { num($0.text) }, own = a.contains { ["screen", "屏幕"].contains($0.text.lowercased()) }
            if a.contains(where: { ["add", "more", "接着"].contains($0.text.lowercased()) }) { return .command(.sheet(nil, nil)) }
            if v.isEmpty { return .command(.sheet(own ? .screen : .over, nil)) }
            guard v.count == 4 else { return .bad("svg 后面要么不写，要么写 screen 或 add，要么写 左 上 宽 高 四个数") }
            if slip(v) { return .bad(pixels) }
            guard v.allSatisfy(ok), v[2] >= 5, v[3] >= 5 else { return .bad("svg 后面是 左 上 宽 高，都在 0 到 1000 之间") }
            return .command(.sheet(own ? .screen : .part, [v[0], v[1], min(v[2], 1000 - v[0]), min(v[3], 1000 - v[1])]))
        case "size": guard let v = a.first.flatMap({ num($0.text.replacingOccurrences(of: "x", with: "")) }), v > 0 else { return bad() }; return .command(.letters(min(3, max(0.8, v))))
        case "say", "answer": return a.isEmpty ? .blank : .command(.say(a.map(\.text).joined(separator: " ")))
        case "show":
            // Title first, then one entry per quoted string; a single string may carry its own line breaks.
            let l = a.flatMap { $0.text.components(separatedBy: "\n") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return l.isEmpty ? bad() : .command(.show(l))
        case "ask": return a.isEmpty ? bad() : .command(.ask(a.map(\.text).joined(separator: " ")))
        case "done", "finish": return .command(.done(a.map(\.text).joined(separator: " ")))
        case "ignore": return .command(.ignore)
        default: return bad()
        }
    }
    private static func ok(_ v: Double) -> Bool { v >= 0 && v <= 1000 }
    private static func num(_ s: String) -> Double? { Double(s.trimmingCharacters(in: CharacterSet(charactersIn: ",()[]"))) }

    /// A short sentence rather than a botched command.
    static func isProse(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard (4...80).contains(t.count), let f = t.unicodeScalars.first, (0x4E00...0x9FFF).contains(f.value) else { return false }
        return !t.contains("#") && !t.contains("\"")
    }
    struct Token { var text: String; var quoted: Bool }
    static func tokens(_ s: String) -> [Token]? {
        var out: [Token] = [], cur = "", inQ = false, had = false, esc = false
        for c in s {
            if inQ {
                if esc { cur.append(c == "n" ? "\n" : c == "t" ? "\t" : c); esc = false }
                else if c == "\\" { esc = true }
                else if c == "\"" { inQ = false; out.append(Token(text: cur, quoted: true)); cur = ""; had = false }
                else { cur.append(c) }
            } else if c == "\"" { if had { out.append(Token(text: cur, quoted: false)); cur = "" }; inQ = true; had = false }
            else if c == " " || c == "\t" { if had { out.append(Token(text: cur, quoted: false)); cur = ""; had = false } }
            else { cur.append(c); had = true }
        }
        if inQ { return nil }
        if had { out.append(Token(text: cur, quoted: false)) }
        return out
    }
}

/// Now and then the model falls back on the tool-call markup it was trained with: `<invoke name="scroll"><parameter name="direction">up</parameter>…`.
/// What it means is clear, so it is put back into plain commands instead of costing a round.
struct Markup {
    private var verb: String?, args: [String] = [], value: String?, code: [String]?, head = "", loose = ""
    /// Inside a drawing: what has been written of the element not yet complete.
    private var sketch: String?
    private static let tag = try! NSRegularExpression(pattern: #"<(/?)\s*(?:[｜|]+\s*DSML\s*[｜|]+\s*)?(function_calls|tool_calls|calls|invoke|parameter)\b([^>]*)>"#)
    private static let title = try! NSRegularExpression(pattern: #"name\s*=\s*"([^"<]*)"#)

    mutating func feed(_ line: String) -> [String] {
        // A block of code is one command, however many lines it takes.
        let bare = line.trimmingCharacters(in: .whitespaces).lowercased()
        if code != nil { if bare.hasPrefix("```") { return closeCode() }; code!.append(line); return [] }
        if sketch != nil { return strokes(line) }
        if bare.hasPrefix("```svg") { sketch = ""; return ["sheet " + line.trimmingCharacters(in: .whitespaces).dropFirst(6).trimmingCharacters(in: .whitespaces)] }
        // A drawing with a paper of its own, though nobody said where to: not one laid over the picture.
        if bare.hasPrefix("<svg") { sketch = ""; return [bare.contains("viewbox") && !bare.contains("0 0 1000 1000") ? "sheet screen" : "sheet"] + strokes(line) }
        if bare == "```js" || bare == "```javascript" || bare == "js ```js" { code = []; head = ""; return [] }
        // With a name and a condition it is a reflex: run each time the condition holds.
        if bare.hasPrefix("```js ") || bare.hasPrefix("```javascript ") { let l = line.trimmingCharacters(in: .whitespaces); head = String(l[l.index(after: l.firstIndex(of: " ")!)...]).trimmingCharacters(in: .whitespaces); if head.lowercased().hasPrefix("reflex ") { head = String(head.dropFirst(7)) }; code = []; return [] }
        let ns = line as NSString, tags = line.contains("<") ? Self.tag.matches(in: line, range: NSRange(location: 0, length: ns.length)) : []
        if tags.isEmpty, verb == nil, value == nil { return [line] }
        var out: [String] = [], at = 0
        func words(_ s: String, _ m: inout Markup) { if m.value != nil { m.value! += s } else if s.trimmingCharacters(in: .whitespaces).isEmpty { return } else if m.verb == nil { out.append(s) } else { m.loose += (m.loose.isEmpty ? "" : "\n") + s } }
        for t in tags {
            words(ns.substring(with: NSRange(location: at, length: t.range.location - at)), &self); at = t.range.location + t.range.length
            let close = t.range(at: 1).length > 0, kind = ns.substring(with: t.range(at: 2)), rest = ns.substring(with: t.range(at: 3))
            let name = Self.title.firstMatch(in: rest, range: NSRange(location: 0, length: (rest as NSString).length)).map { (rest as NSString).substring(with: $0.range(at: 1)) }
            switch (kind, close) {
            case ("parameter", false): value = ""
            case ("parameter", true): if let v = value { args.append(v); value = nil }; if verb == nil { out += finish() }
            case ("invoke", false): out += finish(); verb = name ?? ""
            case ("invoke", true): out += finish()
            default: break
            }
        }
        words(ns.substring(from: at), &self)
        // With no call around it, a parameter holds commands, one to a line.
        if verb == nil, let v = value, !v.trimmingCharacters(in: .whitespaces).isEmpty { out += v.split(whereSeparator: \.isNewline).map(String.init); value = "" } else if value != nil { value! += "\n" }
        return out
    }
    /// Hands over every element that is complete; the rest waits for its other half.
    private mutating func strokes(_ line: String) -> [String] {
        let bare = line.trimmingCharacters(in: .whitespaces)
        if bare.hasPrefix("```") { let l = whole(true); sketch = nil; return l + ["sheet end"] }
        // A command among the elements, or after an end that was forgotten: carried out, and the sheet stays open.
        if sketch!.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !bare.isEmpty, !bare.hasPrefix("<"), let v = bare.split(separator: " ").first, Parser.verbs.contains(String(v)) { return [line] }
        sketch! += line + "\n"
        return whole(false)
    }
    private mutating func whole(_ last: Bool) -> [String] {
        var out: [String] = []
        scan: while let a = sketch!.firstIndex(of: "<") {
            let rest = sketch![a...]
            if rest.hasPrefix("<!--") { guard let e = rest.range(of: "-->") else { break }; sketch = String(rest[e.upperBound...]); continue }
            var q: Character?, end: String.Index?, i = rest.startIndex
            while i < rest.endIndex { let c = rest[i]; if let k = q { if c == k { q = nil } } else if c == "\"" || c == "'" { q = c } else if c == ">" { end = i; break }; i = rest.index(after: i) }
            guard var e = end else { break }
            // Words and tables come with what is inside them.
            for t in ["text", "table", "chart", "flow"] where rest.lowercased().hasPrefix("<" + t) && !rest[...e].hasSuffix("/>") { guard let z = rest.range(of: "</\(t)>", options: .caseInsensitive) else { break scan }; e = rest.index(before: z.upperBound) }
            // Said on the element instead of behind the fence.
            if rest.lowercased().hasPrefix("<svg"), rest[...e].range(of: #"\sscreen[\s>/]"#, options: .regularExpression) != nil { out.append("sheet screen") }
            out.append("ink " + (["<table", "<chart", "<flow"].contains(where: rest.lowercased().hasPrefix) ? String(rest[...e]) : rest[...e].replacingOccurrences(of: "\n", with: " "))); sketch = String(rest[rest.index(after: e)...])
        }
        if last { sketch = "" }
        return out
    }
    /// A command as the model wrote it: code goes back into its block.
    static func plain(_ l: String) -> String {
        if l.hasPrefix("ink <") { return String(l.dropFirst(4)) }; if l == "sheet end" { return "```" }; if l == "sheet" || l.hasPrefix("sheet ") { return "```svg" + l.dropFirst(5) }
        guard let r = l.range(of: #"(^|\sdo )js [A-Za-z0-9+/=]+$"#, options: .regularExpression), let d = Data(base64Encoded: String(l[r]).components(separatedBy: "js ").last ?? ""), let t = String(data: d, encoding: .utf8) else { return l }
        let head = l[..<r.lowerBound]; return "```js" + (head.isEmpty ? "" : " " + head.replacingOccurrences(of: "reflex ", with: "")) + "\n" + t + "\n```"
    }
    private mutating func closeCode() -> [String] { let t = (code ?? []).joined(separator: "\n"); code = nil
        // Commands put in a code block by mistake are still commands.
        let lines = t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if head.isEmpty, !lines.isEmpty, lines.allSatisfy({ l in guard let v = l.split(separator: " ").first, Parser.verbs.contains(String(v)), case .command = Parser.parse(l) else { return false }; return true }) { return lines }
        return lines.isEmpty ? [] : [(head.isEmpty ? "" : "reflex " + head.replacingOccurrences(of: #"\s+do$"#, with: "", options: .regularExpression) + " do ") + "js " + Data(t.utf8).base64EncodedString()] }
    mutating func finish() -> [String] {
        if code != nil { return closeCode() }
        if sketch != nil { let l = whole(true); sketch = nil; return l + ["sheet end"] }
        if let v = value { args.append(v) }
        // Written straight into the call, without saying it is a parameter.
        if args.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }), !loose.isEmpty { args = [loose] }; loose = ""
        let v = verb?.lowercased(), a = args.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        verb = nil; args = []; value = nil
        if let v, let f = v.split(separator: " ").first, v.contains(" "), Parser.verbs.contains(String(f)) { return [v] + a.flatMap { $0.split(whereSeparator: \.isNewline).map(String.init) } }
        guard let v, Parser.verbs.contains(v) else { return a.flatMap { $0.split(whereSeparator: \.isNewline).map(String.init) } }
        let bare = ["key", "stay", "scroll", "hold", "wait", "zoom", "path", "place", "tick", "look", "read", "slide", "grid", "drag", "use", "middle", "long", "move", "down", "up"].contains(v)
        return [([v] + a.map { x in bare || x.hasPrefix("#") || x.hasPrefix("\"") || x.split(separator: " ").allSatisfy({ Double($0) != nil }) ? x : "\"" + x.replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n") + "\"" }).joined(separator: " ")]
    }
}
