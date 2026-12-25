import CoreGraphics
import Foundation

/// One stroke of the pen, worked out in points on the screen, counted from the top left.
struct Figure {
    struct Words { var s: String, at: CGPoint, size: CGFloat, anchor: CGFloat, bold: Bool, angle: CGFloat, wrap: CGFloat = 0 }
    /// Its own name and those of the groups it is in.
    var names: [String] = []
    var path: CGPath?
    var words: Words?
    var fill: CGColor?, stroke: CGColor?
    var width: CGFloat = 0, opacity: CGFloat = 1
    var dash: [CGFloat] = []
    var round = true, hole = false
    /// Where a tip belongs: at the beginning, at the end.
    var tips = (false, false)
    /// An arrow as it was written, and the control it points at: it stops at the edge instead of lying across the words.
    var arrow: (tail: CGPoint, tip: CGPoint)?, aim: CGRect?
    /// Words written without a place: they go where the ones of the same name stood. Whether they say how large they are.
    var loose = false, sized = false
    /// How far in front it lies, and the part it was asked to lie behind.
    var z = 0.0, behind: String?
    /// Lies on a ground of its own and needs no edging.
    var bare = false
    var box: CGRect { path?.boundingBoxOfPath ?? words.map { w in let l = CGFloat(w.s.count) * w.size; return CGRect(x: w.at.x - l * w.anchor, y: w.at.y - w.size, width: l, height: w.size * 1.3) } ?? .null }
}

/// The part of SVG a model needs for drawing, read one element at a time so that each stroke can appear as soon as it is written.
struct Svg {
    /// The sheet in points, and how its own units are laid over it. `flat`: straight over a picture, so both axes stretch with it.
    var rect: CGRect, view = CGRect(x: 0, y: 0, width: 1000, height: 1000), flat = false
    static let accent = CGColor(srgbRed: 0.2, green: 0.83, blue: 0.74, alpha: 1)
    private typealias Style = [String: String]
    private var stack: [(Style, CGAffineTransform)] = [([:], .identity)], groups = [""], hind: [String?] = []
    /// Whether the size of the paper was given, and whether anything is on it yet.
    private var sized = false, begun = false
    private var paints: [String: CGColor] = [:], paint = "", asleep = 0
    init(rect: CGRect, flat: Bool) { self.rect = rect; self.flat = flat }

    private var scale: (CGFloat, CGFloat) {
        let x = rect.width / max(1, view.width), y = rect.height / max(1, view.height)
        return flat ? (x, y) : (min(x, y), min(x, y))
    }
    /// From the sheet's own units to points.
    var base: CGAffineTransform {
        let (x, y) = scale
        return CGAffineTransform(a: x, b: 0, c: 0, d: y, tx: rect.midX - view.midX * x, ty: rect.midY - view.midY * y)
    }
    private var unit: CGFloat { let (x, y) = scale; return (x * y).squareRoot() }

    /// Splits a tag into its name, its attributes and the words inside.
    static func read(_ tag: String) -> (name: String, close: Bool, empty: Bool, a: [String: String], inner: String)? {
        guard let m = tag.range(of: #"^\s*<\s*/?\s*[A-Za-z][A-Za-z0-9:]*"#, options: .regularExpression) else { return nil }
        let head = tag[m], name = head.filter { $0.isLetter || $0.isNumber }.lowercased(), close = head.contains("/")
        // Up to the end of the opening tag; ">" inside quotes does not count.
        var q: Character?, end = tag.endIndex, i = m.upperBound
        while i < tag.endIndex { let c = tag[i]; if let k = q { if c == k { q = nil } } else if c == "\"" || c == "'" { q = c } else if c == ">" { end = i; break }; i = tag.index(after: i) }
        let body = String(tag[m.upperBound..<end]); var a: [String: String] = [:]
        let ns = body as NSString
        for x in attr.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            let v = [2, 3, 4].map { x.range(at: $0) }.first { $0.location != NSNotFound }
            a[ns.substring(with: x.range(at: 1)).lowercased()] = v.map { ns.substring(with: $0) } ?? ""
        }
        for d in (a["style"] ?? "").split(separator: ";") { let p = d.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }; if p.count == 2 { a[p[0].lowercased()] = p[1] } }
        var inner = ""
        if end < tag.endIndex { inner = String(tag[tag.index(after: end)...]).replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression) }
        for (k, v) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&amp;", "&")] { inner = inner.replacingOccurrences(of: k, with: v) }
        return (name, close, body.trimmingCharacters(in: .whitespaces).hasSuffix("/"), a, inner.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    private static let attr = try! NSRegularExpression(pattern: #"([A-Za-z_][\w:.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>/]+))"#)
    private static let passed: Set<String> = ["fill", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin", "stroke-dasharray", "opacity", "fill-opacity", "stroke-opacity", "font-size", "font-weight", "text-anchor", "fill-rule", "color", "marker-end", "marker-start"]

    enum Taken { case figure(Figure), figures([Figure]), nothing, bad(String) }
    mutating func take(_ tag: String) -> Taken {
        guard let (name, close, empty, a, inner) = Self.read(tag) else { return .bad("认不出这一笔") }
        // What is only defined is not drawn, but its colours are worth knowing.
        if ["defs", "clippath", "mask", "filter", "marker", "pattern", "symbol"].contains(name) { if close { asleep = max(0, asleep - 1) } else if !empty { asleep += 1 }; return .nothing }
        if ["lineargradient", "radialgradient"].contains(name) { paint = close ? "" : a["id"] ?? ""; return .nothing }
        if name == "stop" { if !paint.isEmpty, paints[paint] == nil, let c = Self.colour(a["stop-color"] ?? "") { paints[paint] = c }; return .nothing }
        if asleep > 0 { return .nothing }
        if name == "svg" {
            if !close, let v = a["viewbox"].map(Self.numbers), v.count == 4, v[2] > 0, v[3] > 0 { sized = true; view = CGRect(x: v[0], y: v[1], width: v[2], height: v[3]) }
            return .nothing
        }
        if name == "g" || name == "a" { if close { if stack.count > 1 { stack.removeLast(); groups.removeLast() } } else if !empty { stack.append(style(a)); groups.append(a["id"] ?? "") }; if close { if !hind.isEmpty { hind.removeLast() } } else if !empty { hind.append(a["behind"] ?? hind.last ?? nil) }; return .nothing }
        // Places beyond a thousand on a paper whose size was not given: the wide one was meant.
        if !flat, !close, !sized, !begun {
            begun = true; let far = ["x", "cx", "x1", "x2"].compactMap { Self.length(a[$0], 1000) }.max() ?? 0, wide = Self.length(a["width"], 1000) ?? 0
            if far + (a["x"] != nil ? wide : 0) > 1050 { view = CGRect(x: 0, y: 0, width: 1600, height: 900) }
        }
        if name == "table" { return close ? .nothing : table(tag, a) }
        if name == "chart" { return close ? .nothing : chart(tag, a) }
        if close || ["title", "desc", "style", "animate", "animatetransform", "tspan"].contains(name) { return .nothing }
        let (s, t) = style(a)
        func n(_ k: String, _ d: CGFloat = 0) -> CGFloat { Self.length(a[k], k.hasPrefix("y") || k == "cy" || k == "height" ? view.height : view.width) ?? d }
        var p: CGPath?, dot = false, open = false
        switch name {
        case "circle": let r = n("r"); guard r > 0 else { return .bad("圆要有 r") }; dot = true; p = CGPath(ellipseIn: CGRect(x: n("cx") - r, y: n("cy") - r, width: r * 2, height: r * 2), transform: nil)
        case "ellipse": let r = n("rx"), k = n("ry"); guard r > 0, k > 0 else { return .bad("椭圆要有 rx 和 ry") }; p = CGPath(ellipseIn: CGRect(x: n("cx") - r, y: n("cy") - k, width: r * 2, height: k * 2), transform: nil)
        case "rect":
            let w = n("width"), h = n("height"); guard w > 0, h > 0 else { return .bad("方框要有 width 和 height") }
            let rx = min(w / 2, a["rx"] == nil ? n("ry") : n("rx")), ry = min(h / 2, a["ry"] == nil ? rx : n("ry"))
            p = CGPath(roundedRect: CGRect(x: n("x"), y: n("y"), width: w, height: h), cornerWidth: max(0, rx), cornerHeight: max(0, ry), transform: nil)
        case "line", "arrow": let m = CGMutablePath(); m.move(to: CGPoint(x: n("x1"), y: n("y1"))); m.addLine(to: CGPoint(x: n("x2"), y: n("y2"))); p = m; open = true
        case "polyline", "polygon":
            let v = Self.numbers(a["points"] ?? ""); guard v.count >= 4 else { return .bad("points 至少要两个点") }
            let m = CGMutablePath(); for i in stride(from: 0, to: v.count - 1, by: 2) { let q = CGPoint(x: v[i], y: v[i + 1]); if i == 0 { m.move(to: q) } else { m.addLine(to: q) } }
            if name == "polygon" { m.closeSubpath() } else { open = true }
            p = m
        case "path": guard let q = Self.path(a["d"] ?? "") else { return .bad("path 的 d 写错了") }; p = q; open = (a["d"] ?? "").range(of: "z", options: .caseInsensitive) == nil
        case "text": guard !inner.isEmpty else { return .nothing }
        default: return .bad("不支持 \(name)")
        }
        var f = Figure(); f.names = (groups + [a["id"] ?? ""]).filter { !$0.isEmpty }; f.behind = a["behind"] ?? hind.last ?? nil
        let k = unit * abs(t.a * t.d - t.b * t.c).squareRoot(), all = t.concatenating(base)
        f.opacity = max(0, min(1, Self.length(s["opacity"], 1) ?? 1))
        func ink(_ key: String, _ d: CGColor?) -> CGColor? {
            guard let v = s[key], !v.isEmpty else { return d }
            let c = v.hasPrefix("url") ? paints.first { v.contains("#" + $0.key) }?.value ?? CGColor(gray: 0.6, alpha: 1) : v == "currentColor" ? Self.colour(s["color"] ?? "") ?? Self.accent : Self.colour(v)
            return c.flatMap { c in Self.length(s[key + "-opacity"], 1).flatMap { c.copy(alpha: c.alpha * max(0, min(1, $0))) } ?? c }
        }
        if name == "text" {
            if s["fill"] == "none", s["stroke"].map({ $0 == "none" }) ?? true { return .nothing }
            let v = s["font-weight"] ?? "", side: [String: CGFloat] = ["middle": 0.5, "end": 1], o = side[s["text-anchor"] ?? ""] ?? 0
            f.fill = ink("fill", nil)
            f.loose = a["x"] == nil && a["y"] == nil && a["transform"] == nil; f.sized = a["font-size"] != nil
            f.words = .init(s: inner, at: CGPoint(x: n("x"), y: n("y")).applying(all), size: max(6, (Self.length(s["font-size"], 1) ?? 32) * k), anchor: o, bold: v.contains("bold") || (Int(v) ?? 0) >= 600, angle: atan2(t.b, t.a), wrap: a["width"].flatMap { Self.length($0, 1) }.map { $0 * abs(t.a) } ?? 0)
            return .figure(f)
        }
        guard var q = p else { return .bad("认不出这一笔") }
        // Over a picture nothing is filled unless it says so: the point is to show what lies beneath.
        let bare = s["fill"] == nil && (flat || open)
        f.stroke = ink("stroke", bare ? Self.accent : nil); f.fill = bare ? nil : ink("fill", CGColor(gray: 0, alpha: 1))
        if name == "arrow" || !(s["marker-end"] ?? "none").hasPrefix("none") { f.tips.1 = true }
        if !(s["marker-start"] ?? "none").hasPrefix("none") { f.tips.0 = true }
        if f.stroke != nil { f.width = max(flat ? 2 : 0.5, (Self.length(s["stroke-width"], view.width) ?? (flat ? 5 : 1)) * k) }
        if f.fill == nil, f.stroke == nil { return .nothing }
        f.dash = Self.numbers(s["stroke-dasharray"] ?? "").map { max(0.1, $0 * k) }; if f.dash.allSatisfy({ $0 <= 0.1 }) { f.dash = [] }
        f.round = flat || s["stroke-linecap"] == "round" || s["stroke-linejoin"] == "round"; f.hole = s["fill-rule"] == "evenodd"
        // A circle stays a circle and a small star a star, however wide the picture beneath is.
        let b = q.boundingBoxOfPath, small = !open && b.width < 170 && b.height < 170 && b.width > 0 && b.height > 0 && max(b.width / b.height, b.height / b.width) < 2.6
        var m = all
        if flat, dot || small {
            let c = CGPoint(x: b.midX, y: b.midY).applying(all), o = CGPoint(x: b.midX, y: b.midY).applying(t)
            m = t.concatenating(CGAffineTransform(a: unit, b: 0, c: 0, d: unit, tx: c.x - o.x * unit, ty: c.y - o.y * unit))
        }
        // A turn without a centre is about the corner of the page. Over a picture nobody means that: it turns where it is.
        if flat, let w = a["transform"], w.contains("rotate"), !w.contains("translate"), !w.contains("matrix"), Self.numbers(String(w.drop { $0 != "(" }.dropFirst())).count == 1, let turn = Self.length(String(w.drop { $0 != "(" }.dropFirst()), 1) {
            let c = CGPoint(x: b.midX, y: b.midY).applying(base), r = turn * .pi / 180, k = dot || small ? CGSize(width: unit, height: unit) : CGSize(width: base.a, height: base.d)
            m = CGAffineTransform(translationX: -b.midX, y: -b.midY).concatenating(CGAffineTransform(scaleX: k.width, y: k.height)).concatenating(CGAffineTransform(rotationAngle: r)).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
        }
        q = q.copy(using: &m) ?? q; f.path = q
        let e = q.boundingBoxOfPath
        guard e.minX.isFinite, e.maxX.isFinite, e.minY.isFinite, e.maxY.isFinite, e.width < 40_000, e.height < 40_000 else { return .bad("这一笔的坐标不对") }
        return .figure(f)
    }
    /// What stands between the tags, a row to a line and "|" between the cells.
    private static func rows(_ tag: String) -> [[String]]? {
        guard let i = tag.firstIndex(of: ">"), let e = tag.range(of: "</", options: .backwards), i < e.lowerBound else { return nil }
        var t = String(tag[tag.index(after: i)..<e.lowerBound])
        // Written the way a web page has it.
        if t.range(of: "<tr", options: .caseInsensitive) != nil { t = t.replacingOccurrences(of: "\n", with: " "); for (k, v) in [("</t[dh]>\\s*</tr>", "\n"), ("</tr>", "\n"), ("</t[dh]>", "|")] { t = t.replacingOccurrences(of: k, with: v, options: [.regularExpression, .caseInsensitive]) } }
        t = t.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        var rows = t.split(whereSeparator: \.isNewline).map { l -> [String] in var s = l.trimmingCharacters(in: .whitespaces); if s.hasPrefix("|"), s.hasSuffix("|"), s.count > 1 { s = String(s.dropFirst().dropLast()) }; return s.isEmpty ? [] : s.replacingOccurrences(of: "｜", with: "|").components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) } }
        rows = rows.filter { r in !r.isEmpty && !(r.count > 1 && r.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) }
        return rows
    }
    private func room(_ a: [String: String]) -> CGRect {
        func v(_ k: String, _ d: CGFloat, _ whole: CGFloat) -> CGFloat { Self.length(a[k], whole) ?? d }
        let x = v("x", view.minX + view.width * 0.05, view.width), y = v("y", view.minY + view.height * 0.1, view.height)
        return CGRect(x: x, y: y, width: max(1, v("width", view.maxX - view.width * 0.05 - x, view.width)), height: max(1, v("height", view.maxY - view.height * 0.08 - y, view.height)))
    }
    private static func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
    /// Numbers drawn to scale: bars, a line, or a round. The scale is worked out here, so that the marks and the numbers agree.
    private mutating func chart(_ tag: String, _ a: [String: String]) -> Taken {
        guard var rows = Self.rows(tag), !rows.isEmpty else { return .bad("chart 里每行写 名称|数值") }
        func value(_ s: String) -> CGFloat? { Self.numbers(s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "¥$￥ "))).first }
        // A first row without numbers names the series.
        var series: [String] = []; if rows[0].count > 1, rows[0].dropFirst().allSatisfy({ value($0) == nil }) { series = Array(rows.removeFirst().dropFirst()) }
        rows = rows.filter { $0.count > 1 && $0.dropFirst().contains { value($0) != nil } }
        // One row of many numbers is the same thing lying on its side.
        if rows.count == 1, rows[0].count > 2 { let r = rows[0].dropFirst().map { $0 }; rows = r.enumerated().map { [$0 < series.count ? series[$0] : "\($0 + 1)", $1] }; series = [] }
        guard !rows.isEmpty, rows.count <= 60 else { return .bad("chart 里每行写 名称|数值，一行一项") }
        let q = room(a), id = a["id"] ?? "图表", kind = a["type"] ?? "bar", hues = (a["fill"] ?? a["colors"]).map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } } ?? [], stock = ["#2f6fed", "#f59e0b", "#10a37f", "#e5484d", "#8b5cf6", "#0ea5b7", "#ec4899", "#84a322"]
        func hue(_ i: Int) -> String { hues.isEmpty ? stock[i % stock.count] : hues[i % hues.count] }
        let v = rows.map { $0.dropFirst().map { value($0) ?? 0 } }, n = v.map(\.count).max() ?? 1, size = Self.length(a["font-size"], 1) ?? min(view.height * 0.045, q.height * 0.075)
        var out: [Figure] = []
        func draw(_ s: String) { if case .figure(var f) = take(s) { f.names.insert(id, at: 0); f.bare = !out.isEmpty; out.append(f) } }
        func say(_ s: String, _ x: CGFloat, _ y: CGFloat, _ side: String = "middle", _ c: String = "#1c2433", bold: Bool = false, big: CGFloat = 1) { draw("<text x=\"\(x)\" y=\"\(y)\" font-size=\"\(size * big)\" text-anchor=\"\(side)\" fill=\"\(c)\"\(bold ? " font-weight=\"bold\"" : "")>\(Self.safe(s))</text>") }
        draw("<rect x=\"\(q.minX)\" y=\"\(q.minY)\" width=\"\(q.width)\" height=\"\(q.height)\" rx=\"\(size * 0.5)\" fill=\"white\"/>")
        var top = q.minY + size * 0.9
        if let t = a["title"], !t.isEmpty { say(t, q.midX, top + size * 0.9, bold: true, big: 1.25); top += size * 2 }
        if kind.hasPrefix("pie") || kind.hasPrefix("dough") {
            let all = v.reduce(0) { $0 + max(0, $1.first ?? 0) }; guard all > 0 else { return .bad("饼图的数值要大于 0") }
            let r = min(q.width * 0.24, (q.maxY - top - size) / 2), c = CGPoint(x: q.minX + q.width * 0.3, y: top + r), high = min(size * 1.7, (q.maxY - top - size) / CGFloat(rows.count)); var at = -CGFloat.pi / 2
            for (i, row) in rows.enumerated() {
                let part = max(0, v[i].first ?? 0) / all, to = at + part * 2 * .pi, p = CGPoint(x: c.x + r * cos(at), y: c.y + r * sin(at)), e = CGPoint(x: c.x + r * cos(to), y: c.y + r * sin(to))
                draw(part > 0.999 ? "<circle cx=\"\(c.x)\" cy=\"\(c.y)\" r=\"\(r)\" fill=\"\(hue(i))\"/>" : "<path d=\"M\(c.x) \(c.y) L\(p.x) \(p.y) A\(r) \(r) 0 \(part > 0.5 ? 1 : 0) 1 \(e.x) \(e.y) Z\" fill=\"\(hue(i))\" stroke=\"white\" stroke-width=\"4\"/>")
                let y = top + r - high * CGFloat(rows.count) / 2 + high * (CGFloat(i) + 0.5); draw("<rect x=\"\(q.minX + q.width * 0.6)\" y=\"\(y - size * 0.4)\" width=\"\(size * 0.8)\" height=\"\(size * 0.8)\" rx=\"\(size * 0.2)\" fill=\"\(hue(i))\"/>")
                say("\(row[0])  \(row[1])（\(Int((part * 100).rounded()))%）", q.minX + q.width * 0.6 + size * 1.2, y + size * 0.36, "start"); at = to
            }
            return .figures(out)
        }
        let high = max(0, v.flatMap { $0 }.max() ?? 1), low = min(0, v.flatMap { $0 }.min() ?? 0), span = max(high - low, 1e-9), rough = span / 4, ten = pow(10, floor(log10(rough))), step = [1, 2, 2.5, 5, 10].map { $0 * ten }.first { $0 >= rough * 0.999 } ?? ten * 10
        let hi = max(step, ceil(high / step - 1e-9) * step), lo = floor(low / step + 1e-9) * step
        func short(_ x: CGFloat) -> String { let r = (x * 1000).rounded() / 1000; return r == r.rounded() ? "\(Int(r))" : "\(Double(r))" }
        if series.count > 1 { var x = q.maxX - size; for (i, s) in series.enumerated().reversed() { x -= size * CGFloat(s.count) + size * 0.4; say(s, x + size * 0.2, top + size * 0.8, "start"); x -= size; draw("<rect x=\"\(x)\" y=\"\(top)\" width=\"\(size * 0.8)\" height=\"\(size * 0.8)\" rx=\"\(size * 0.2)\" fill=\"\(hue(i))\"/>"); x -= size * 0.6 }; top += size * 1.5 }
        let ticks = Int(((hi - lo) / step).rounded()), left = q.minX + size * (1.4 + 0.6 * CGFloat((0...ticks).map { short(lo + CGFloat($0) * step).count }.max() ?? 1)), right = q.maxX - size, bottom = q.maxY - size * 2.1; top += size
        guard ticks <= 40, right > left, bottom > top else { return .bad("chart 的 width 和 height 太小") }
        func level(_ x: CGFloat) -> CGFloat { bottom - (x - lo) / (hi - lo) * (bottom - top) }
        for i in 0...ticks { let x = lo + CGFloat(i) * step, y = level(x); draw("<line x1=\"\(left)\" y1=\"\(y)\" x2=\"\(right)\" y2=\"\(y)\" stroke=\"\(abs(x) < step * 0.01 ? "#5b6677" : "#dbe1ea")\" stroke-width=\"3\"/>"); say(short(x), left - size * 0.5, y + size * 0.32, "end", "#5b6677", big: 0.85) }
        let slot = (right - left) / CGFloat(rows.count), few = rows.count * n <= 24
        for (i, row) in rows.enumerated() where rows.count <= 16 || i % (rows.count / 12 + 1) == 0 { say(row[0], left + slot * (CGFloat(i) + 0.5), bottom + size * 1.35) }
        for k in 0..<n {
            if kind.hasPrefix("line") {
                let p = v.enumerated().compactMap { i, r in k < r.count ? CGPoint(x: left + slot * (CGFloat(i) + 0.5), y: level(r[k])) : nil }
                if p.count > 1 { draw("<polyline points=\"\(p.map { "\($0.x),\($0.y)" }.joined(separator: " "))\" fill=\"none\" stroke=\"\(hue(k))\" stroke-width=\"8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>") }
                for (i, c) in p.enumerated() { draw("<circle cx=\"\(c.x)\" cy=\"\(c.y)\" r=\"\(size * 0.24)\" fill=\"white\" stroke=\"\(hue(k))\" stroke-width=\"6\"/>"); if few { let dip = i > 0 && i + 1 < p.count && p[i - 1].y < c.y && p[i + 1].y < c.y; say(rows[i][k + 1], c.x, dip ? c.y + size * 1.3 : c.y - size * 0.7, bold: true) } }
            } else {
                let w = slot * 0.62 / CGFloat(n)
                for (i, r) in v.enumerated() where k < r.count { let x = left + slot * (CGFloat(i) + 0.19) + w * CGFloat(k), y0 = level(0), y = level(r[k]); if abs(y - y0) > 0.5 { draw("<rect x=\"\(x)\" y=\"\(min(y, y0))\" width=\"\(w * 0.94)\" height=\"\(abs(y - y0))\" rx=\"\(min(size * 0.2, abs(y - y0) / 2))\" fill=\"\(n == 1 && !hues.isEmpty ? hue(i) : hue(k))\"/>") }; if few { say(rows[i][k + 1], x + w * 0.47, r[k] < 0 ? y + size : y - size * 0.35, bold: true) } }
            }
        }
        return .figures(out)
    }
    /// Rows of cells, laid out here: a model writes what is in them and need not work out where the lines go.
    private mutating func table(_ tag: String, _ a: [String: String]) -> Taken {
        guard let rows = Self.rows(tag) else { return .bad("table 要有内容和 </table>") }
        let n = rows.map(\.count).max() ?? 0
        guard n > 0, n <= 20, rows.count <= 40 else { return .bad("table 里每行一排，格子之间用 | 隔开") }
        func v(_ k: String, _ d: CGFloat, _ whole: CGFloat) -> CGFloat { Self.length(a[k], whole) ?? d }
        let x = v("x", view.minX + view.width * 0.05, view.width), y = v("y", view.minY + view.height * 0.1, view.height), w = v("width", view.maxX - view.width * 0.05 - x, view.width), h = v("height", min(view.maxY - view.height * 0.08 - y, CGFloat(rows.count) * view.height * 0.16), view.height)
        guard w > 0, h > 0 else { return .bad("table 的 width 和 height 不对") }
        // A column is as wide as what is in it asks for, within reason.
        func wide(_ s: String) -> CGFloat { s.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E80 ? 1 : 0.56) } }
        let need = (0..<n).map { c in max(2.4, rows.map { c < $0.count ? wide($0[c]) : 0 }.max() ?? 0) + 1.2 }, sum = need.reduce(0, +), even = CGFloat(n)
        let cols = need.map { w * ($0 / sum * 0.55 + 0.45 / even) }, high = h / CGFloat(rows.count)
        let size = Self.length(a["font-size"], 1) ?? min(high * 0.44, zip(cols, need).map { $0 / ($1 - 0.4) }.min() ?? 30, view.height * 0.07)
        let id = a["id"] ?? "表格", head = a["fill"] ?? "#2f6fed"
        var out: [Figure] = []
        func draw(_ s: String) { if case .figure(var f) = take(s) { f.names.insert(id, at: 0); f.bare = !out.isEmpty; out.append(f) } }
        draw("<rect x=\"\(x)\" y=\"\(y)\" width=\"\(w)\" height=\"\(h)\" rx=\"\(size * 0.3)\" fill=\"white\" stroke=\"#9aa7ba\" stroke-width=\"3\"/>")
        if rows.count > 1 { draw("<path d=\"M\(x) \(y + high) V\(y + size * 0.3) q0 \(-size * 0.3) \(size * 0.3) \(-size * 0.3) H\(x + w - size * 0.3) q\(size * 0.3) 0 \(size * 0.3) \(size * 0.3) V\(y + high) Z\" fill=\"\(head)\"/>") }
        for r in 1..<max(2, rows.count) where r < rows.count { draw("<line x1=\"\(x)\" y1=\"\(y + high * CGFloat(r))\" x2=\"\(x + w)\" y2=\"\(y + high * CGFloat(r))\" stroke=\"#c3ccd9\" stroke-width=\"2\"/>") }
        var at = x
        for c in 0..<n {
            if c > 0 { draw("<line x1=\"\(at)\" y1=\"\(y)\" x2=\"\(at)\" y2=\"\(y + h)\" stroke=\"#c3ccd9\" stroke-width=\"2\"/>") }
            for (r, row) in rows.enumerated() where c < row.count && !row[c].isEmpty {
                draw("<text id=\"\(id):\(r + 1):\(c + 1)\" x=\"\(at + cols[c] / 2)\" y=\"\(y + high * (CGFloat(r) + 0.5) + size * 0.36)\" font-size=\"\(size)\" text-anchor=\"middle\" fill=\"\(r == 0 && rows.count > 1 ? "white" : "#1c2433")\" font-weight=\"\(r == 0 || c == 0 ? "bold" : "normal")\">\(Self.safe(row[c]))</text>")
            }
            at += cols[c]
        }
        return .figures(out)
    }
    private func style(_ a: [String: String]) -> (Style, CGAffineTransform) {
        var (s, t) = stack.last ?? ([:], .identity)
        let o = s["opacity"]
        for (k, v) in a where Self.passed.contains(k) { s[k] = v }
        if let o, let x = Self.length(o, 1), let y = Self.length(a["opacity"], 1) { s["opacity"] = "\(x * y)" }
        if let v = a["transform"] { t = Self.transform(v).concatenating(t) }
        return (s, t)
    }

    // MARK: reading values

    static func numbers(_ s: String) -> [CGFloat] {
        var out: [CGFloat] = [], i = Scan(s); while let n = i.number() { out.append(n) }; return out
    }
    static func length(_ s: String?, _ whole: CGFloat) -> CGFloat? {
        guard let s else { return nil }
        guard let n = numbers(s).first else { return nil }
        return s.contains("%") ? n / 100 * whole : n
    }
    static func transform(_ s: String) -> CGAffineTransform {
        var t = CGAffineTransform.identity
        for part in s.split(separator: ")") {
            let p = part.split(separator: "(", maxSplits: 1).map(String.init); guard p.count == 2 else { continue }
            let v = numbers(p[1]), name = p[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t")); guard let x = v.first else { continue }
            let one: CGAffineTransform
            switch name {
            case "translate": one = CGAffineTransform(translationX: x, y: v.count > 1 ? v[1] : 0)
            case "scale": one = CGAffineTransform(scaleX: x, y: v.count > 1 ? v[1] : x)
            case "rotate": let r = CGAffineTransform(rotationAngle: x * .pi / 180); one = v.count >= 3 ? CGAffineTransform(translationX: -v[1], y: -v[2]).concatenating(r).concatenating(CGAffineTransform(translationX: v[1], y: v[2])) : r
            case "skewX": one = CGAffineTransform(a: 1, b: 0, c: tan(x * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewY": one = CGAffineTransform(a: 1, b: tan(x * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            case "matrix": guard v.count == 6 else { continue }; one = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            default: continue
            }
            // The one written last is applied first.
            t = one.concatenating(t)
        }
        return t
    }
    private static let names: [String: UInt32] = ["black": 0x000000, "white": 0xffffff, "red": 0xff3b30, "green": 0x1e8e3e, "blue": 0x1a73e8, "yellow": 0xffd60a, "orange": 0xff9500, "purple": 0x8e44ad, "pink": 0xff8fb1, "brown": 0x8b5a2b, "gray": 0x808080, "grey": 0x808080, "lightgray": 0xd3d3d3, "lightgrey": 0xd3d3d3, "darkgray": 0x555555, "darkgrey": 0x555555, "silver": 0xc0c0c0, "gold": 0xffc400, "cyan": 0x00bcd4, "teal": 0x14897f, "lime": 0x32d74b, "navy": 0x1c2b5a, "skyblue": 0x87ceeb, "lightblue": 0xadd8e6, "steelblue": 0x4682b4, "darkblue": 0x12307a, "darkgreen": 0x14532d, "lightgreen": 0x90ee90, "limegreen": 0x32cd32, "forestgreen": 0x228b22, "darkred": 0x8b0000, "crimson": 0xdc143c, "tomato": 0xff6347, "coral": 0xff7f50, "salmon": 0xfa8072, "darkorange": 0xff8c00, "beige": 0xf5f5dc, "ivory": 0xfffff0, "khaki": 0xf0e68c, "tan": 0xd2b48c, "chocolate": 0xd2691e, "saddlebrown": 0x8b4513, "sienna": 0xa0522d, "maroon": 0x800000, "magenta": 0xff2d95, "violet": 0xee82ee, "indigo": 0x4b0082, "lavender": 0xe6e6fa, "turquoise": 0x40e0d0, "aqua": 0x00e5ff, "dodgerblue": 0x1e90ff, "royalblue": 0x4169e1, "slategray": 0x708090, "dimgray": 0x696969, "whitesmoke": 0xf5f5f5, "hotpink": 0xff69b4, "deeppink": 0xff1493, "wheat": 0xf5deb3, "peachpuff": 0xffdab9, "moccasin": 0xffe4b5, "olive": 0x808000]
    static func colour(_ raw: String) -> CGColor? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        func rgb(_ v: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a) }
        if s.hasPrefix("#") {
            var h = String(s.dropFirst()); if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }
            guard h.count == 6 || h.count == 8, let v = UInt32(h.prefix(6), radix: 16) else { return nil }
            return rgb(v, h.count == 8 ? CGFloat(UInt32(h.suffix(2), radix: 16) ?? 255) / 255 : 1)
        }
        let v = numbers(String(s.drop { $0 != "(" }.dropFirst()))
        if s.hasPrefix("rgb"), v.count >= 3 { let k: CGFloat = s.contains("%") ? 100 : 255; return CGColor(srgbRed: min(1, v[0] / k), green: min(1, v[1] / k), blue: min(1, v[2] / k), alpha: v.count > 3 ? min(1, v[3]) : 1) }
        if s.hasPrefix("hsl"), v.count >= 3 {
            let h = (v[0].truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 30, q = min(1, v[1] / 100), l = min(1, v[2] / 100), a = q * min(l, 1 - l)
            func f(_ n: CGFloat) -> CGFloat { let k = (n + h).truncatingRemainder(dividingBy: 12); return l - a * max(-1, min(k - 3, 9 - k, 1)) }
            return CGColor(srgbRed: f(0), green: f(8), blue: f(4), alpha: v.count > 3 ? min(1, v[3]) : 1)
        }
        return names[s].map { rgb($0) }
    }

    /// Numbers may run into each other: "1.5.5-3".
    private struct Scan {
        let c: [UInt8]; var i = 0
        init(_ s: String) { c = Array(s.utf8) }
        mutating func skip() { while i < c.count, c[i] <= 32 || c[i] == 44 || c[i] == 37 { i += 1 } }
        /// The next letter, when a letter is next.
        mutating func letter() -> Character? { skip(); guard i < c.count, (65...90).contains(c[i]) || (97...122).contains(c[i]) else { return nil }; i += 1; return Character(UnicodeScalar(c[i - 1])) }
        /// The two switches of an arc are single digits, often written without a gap.
        mutating func flag() -> Bool? { skip(); guard i < c.count, c[i] == 48 || c[i] == 49 else { return nil }; i += 1; return c[i - 1] == 49 }
        mutating func number() -> CGFloat? {
            skip(); let from = i; var dot = false, digits = 0
            if i < c.count, c[i] == 43 || c[i] == 45 { i += 1 }
            while i < c.count { if (48...57).contains(c[i]) { digits += 1; i += 1 } else if c[i] == 46, !dot { dot = true; i += 1 } else { break } }
            guard digits > 0 else { i = from; return nil }
            if i + 1 < c.count, c[i] == 101 || c[i] == 69 { var k = i + 1; if c[k] == 45 || c[k] == 43 { k += 1 }; if k < c.count, (48...57).contains(c[k]) { while k < c.count, (48...57).contains(c[k]) { k += 1 }; i = k } }
            return Double(String(decoding: c[from..<i], as: UTF8.self)).map { CGFloat($0) }
        }
    }
    static func path(_ d: String) -> CGPath? {
        var s = Scan(d), p = CGPoint.zero, start = CGPoint.zero, ctrl: CGPoint?, quad: CGPoint?, cmd: Character = " ", any = false
        let m = CGMutablePath()
        while true {
            if let l = s.letter() { cmd = l } else { s.skip(); if s.i >= s.c.count { break }; if cmd == "M" { cmd = "L" } else if cmd == "m" { cmd = "l" } else if "zZ ".contains(cmd) { return any ? m : nil } }
            let rel = cmd.isLowercase
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { rel ? CGPoint(x: p.x + x, y: p.y + y) : CGPoint(x: x, y: y) }
            func two() -> CGPoint? { guard let x = s.number(), let y = s.number() else { return nil }; return at(x, y) }
            var c2: CGPoint?, q2: CGPoint?
            if !any, !"mM".contains(cmd) { return nil }
            switch cmd.lowercased() {
            case "m": guard let q = two() else { return any ? m : nil }; m.move(to: q); p = q; start = q; any = true
            case "l": guard let q = two() else { return any ? m : nil }; m.addLine(to: q); p = q
            case "h": guard let x = s.number() else { return m }; p.x = rel ? p.x + x : x; m.addLine(to: p)
            case "v": guard let y = s.number() else { return m }; p.y = rel ? p.y + y : y; m.addLine(to: p)
            case "c": guard let a = two(), let b = two(), let q = two() else { return m }; m.addCurve(to: q, control1: a, control2: b); c2 = b; p = q
            case "s": guard let b = two(), let q = two() else { return m }; m.addCurve(to: q, control1: ctrl.map { CGPoint(x: 2 * p.x - $0.x, y: 2 * p.y - $0.y) } ?? p, control2: b); c2 = b; p = q
            case "q": guard let a = two(), let q = two() else { return m }; m.addQuadCurve(to: q, control: a); q2 = a; p = q
            case "t": guard let q = two() else { return m }; let a = quad.map { CGPoint(x: 2 * p.x - $0.x, y: 2 * p.y - $0.y) } ?? p; m.addQuadCurve(to: q, control: a); q2 = a; p = q
            case "a":
                guard let rx = s.number(), let ry = s.number(), let turn = s.number(), let large = s.flag(), let sweep = s.flag(), let q = two() else { return m }
                arc(m, p, q, abs(rx), abs(ry), turn * .pi / 180, large, sweep); p = q
            case "z": m.closeSubpath(); p = start
            default: return any ? m : nil
            }
            ctrl = c2; quad = q2
        }
        return any && !m.isEmpty ? m : nil
    }
    private static func arc(_ m: CGMutablePath, _ a: CGPoint, _ b: CGPoint, _ r1: CGFloat, _ r2: CGFloat, _ phi: CGFloat, _ large: Bool, _ sweep: Bool) {
        guard r1 > 0, r2 > 0, a != b else { m.addLine(to: b); return }
        let c = cos(phi), s = sin(phi), dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2, x = c * dx + s * dy, y = -s * dx + c * dy
        let over = x * x / (r1 * r1) + y * y / (r2 * r2), k = over > 1 ? over.squareRoot() : 1, rx = r1 * k, ry = r2 * k
        let top = max(0, rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x), low = rx * rx * y * y + ry * ry * x * x
        let f = (large == sweep ? -1 : 1) * (low == 0 ? 0 : (top / low).squareRoot()), cx = f * rx * y / ry, cy = -f * ry * x / rx
        let mid = CGPoint(x: c * cx - s * cy + (a.x + b.x) / 2, y: s * cx + c * cy + (a.y + b.y) / 2)
        let from = atan2((y - cy) / ry, (x - cx) / rx); var by = atan2((-y - cy) / ry, (-x - cx) / rx) - from
        if sweep, by < 0 { by += 2 * .pi } else if !sweep, by > 0 { by -= 2 * .pi }
        // A quarter at a time, as curves.
        let n = max(1, Int((abs(by) / (.pi / 2)).rounded(.up))), step = by / CGFloat(n), h = 4 / 3 * tan(step / 4)
        func at(_ t: CGFloat, _ px: CGFloat, _ py: CGFloat) -> CGPoint { let u = rx * (cos(t) + px), v = ry * (sin(t) + py); return CGPoint(x: mid.x + c * u - s * v, y: mid.y + s * u + c * v) }
        for i in 0..<n { let t = from + step * CGFloat(i), u = t + step; m.addCurve(to: i == n - 1 ? b : at(u, 0, 0), control1: at(t, -h * sin(t), h * cos(t)), control2: at(u, h * sin(u), -h * cos(u))) }
    }
}

extension CGColor {
    /// From 0 for black to 1 for white.
    var light: CGFloat { guard let c = converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components, c.count >= 3 else { return 0 }; return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2] }
}
extension CGPath {
    /// The first or last point and the one just before it, for setting a tip.
    func ends() -> (first: (CGPoint, CGPoint), last: (CGPoint, CGPoint))? {
        var pts: [CGPoint] = []
        applyWithBlock { e in
            let p = e.pointee.points
            switch e.pointee.type {
            case .moveToPoint, .addLineToPoint: pts.append(p[0])
            case .addQuadCurveToPoint: pts += [p[0], p[1]]
            case .addCurveToPoint: pts += [p[0], p[1], p[2]]
            default: break
            }
        }
        var u: [CGPoint] = []; for p in pts where u.last.map({ hypot($0.x - p.x, $0.y - p.y) > 0.5 }) ?? true { u.append(p) }
        guard u.count >= 2 else { return nil }
        return ((u[0], u[1]), (u[u.count - 1], u[u.count - 2]))
    }
}

/// Whether the figures in a chart were ever seen, or only remembered.
enum Source {
    /// A number by its leading digits, whatever its unit and commas: 140.6k, 140,600 and 14.06万 are all "1406".
    static func key(_ s: String) -> String { var d = s.filter(\.isNumber); while d.hasPrefix("0") { d.removeFirst() }; while d.hasSuffix("0") { d.removeLast() }; return d }
    static func numbers(_ s: String) -> [String] {
        let t = s.replacingOccurrences(of: #"(?<=\d)[,，](?=\d{3})"#, with: "", options: .regularExpression), n = t as NSString
        return digits.matches(in: t, range: NSRange(location: 0, length: n.length)).map { n.substring(with: $0.range) }
    }
    private static let digits = try! NSRegularExpression(pattern: #"\d+(?:\.\d+)?"#)
    /// The numbers in a chart or table that appear nowhere in what was seen or said. Small round ones say nothing either way.
    static func unseen(_ tag: String, in seen: String) -> [String] { unseen(tag, had: keys(seen)) }
    static func keys(_ s: String) -> Set<String> { Set(numbers(s).map(key).filter { $0.count >= 2 }) }
    static func unseen(_ tag: String, had: Set<String>) -> [String] {
        guard let i = tag.firstIndex(of: ">"), let e = tag.range(of: "</", options: .backwards), i < e.lowerBound else { return [] }
        var mine: [String] = []
        for row in tag[tag.index(after: i)..<e.lowerBound].split(whereSeparator: \.isNewline) { for c in row.split(separator: "|").dropFirst() { for x in numbers(String(c)) where key(x).count >= 2 && !mine.contains(x) { mine.append(x) } } }
        guard mine.count >= 2 else { return [] }
        let lost = mine.filter { x in let k = key(x); return !had.contains(k) && !(k.count >= 3 && had.contains { $0.count >= 3 && ($0.hasPrefix(k) || k.hasPrefix($0)) }) }
        return lost.count * 2 >= mine.count ? lost : []
    }
}

/// Finds a passage among recognised lines. What was written and what was read rarely agree in every character.
enum Passage {
    struct Line { let text: String, box: CGRect }
    /// Same letters whatever their form, one for one, so that places still correspond.
    static func plain(_ s: String) -> [Character] { let t = s.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? s; return Array(t.lowercased()) }
    /// Where `want` begins and ends in the line: exactly, or as nearly as can be told.
    static func spot(_ want: String, _ line: String) -> (from: Int, to: Int, sure: Double)? {
        func bare(_ c: [Character]) -> [(Character, Int)] { c.enumerated().filter { $0.element.isLetter || $0.element.isNumber }.map { ($0.element, $0.offset) } }
        let w = bare(plain(want)).map(\.0), l = bare(plain(line)); guard !w.isEmpty, l.count >= 1 else { return nil }
        var best: (Int, Int, Double)?
        // The best stretch of the same length, counting letters in their place; one missed letter shifts the rest, so a step to either side is allowed.
        for i in l.indices {
            var hit = 0.0, last = i
            for (k, c) in w.enumerated() { for d in [0, 1, -1] where l.indices.contains(i + k + d) && l[i + k + d].0 == c { hit += d == 0 ? 1 : 0.8; last = max(last, i + k + d); break } }
            let sure = hit / Double(w.count); if sure > (best?.2 ?? 0) { best = (l[i].1, l[last].1, sure) }
        }
        return best.map { ($0.0, $0.1, $0.2) }
    }
    static func find<T>(_ from: String, _ to: String, _ l: [(line: Line, T)], box: (T, Range<String.Index>) -> CGRect?) -> [CGRect]? {
        let head = String(from.prefix(14)), tail = String(to.suffix(14))
        guard let a = l.indices.compactMap({ i in spot(head, l[i].line.text).map { (i, $0) } }).max(by: { $0.1.sure < $1.1.sure }), a.1.sure >= 0.6 else { return nil }
        /// Part of a line, from one letter to another, as a box.
        func part(_ i: Int, _ x: Int, _ y: Int) -> CGRect {
            let s = l[i].line.text, b = l[i].line.box, n = max(1, s.count), p = s.index(s.startIndex, offsetBy: min(x, n - 1)), q = s.index(s.startIndex, offsetBy: min(y, n - 1))
            if let r = box(l[i].1, p..<s.index(after: q)), r.width > 0.0005 { return CGRect(x: max(b.minX, r.minX), y: b.minY, width: min(b.maxX, r.maxX) - max(b.minX, r.minX), height: b.height) }
            return CGRect(x: b.minX + b.width * CGFloat(x) / CGFloat(n), y: b.minY, width: b.width * CGFloat(y - x + 1) / CGFloat(n), height: b.height)
        }
        let whole = spot(from, l[a.0].line.text), first = a.1.from
        if to.isEmpty {
            if let whole, whole.sure >= 0.6, from.count <= l[a.0].line.text.count { return [part(a.0, first, max(whole.to, first))] }
            return [part(a.0, first, l[a.0].line.text.count - 1)]
        }
        // The lines of this column from here on: each close below the last, beginning about where the column does.
        var chain = [a.0], left = l[a.0].line.box.minX
        while chain.count < 15 {
            let b = l[chain.last!].line.box, loose = 0.06 + (chain.count == 1 ? 0.05 : 0)
            guard let k = l.indices.filter({ k in !chain.contains(k) && { (c: CGRect) -> Bool in c.minY > b.minY + b.height * 0.4 && c.minY < b.maxY + b.height * 1.6 && c.minX < b.maxX && c.maxX > b.minX && abs(c.minX - left) < loose }(l[k].line.box) }).min(by: { l[$0].line.box.minY < l[$1].line.box.minY }) else { break }
            chain.append(k); left = l[k].line.box.minX
        }
        // Read as one, for the last words may themselves run over the end of a line.
        let texts = chain.enumerated().map { i, k in i == 0 ? String(l[k].line.text.dropFirst(first)) : l[k].line.text }
        if let z = spot(tail, texts.joined()), z.sure >= 0.6 {
            var out: [CGRect] = [], left = z.to
            for (i, k) in chain.enumerated() {
                let n = texts[i].count, from = i == 0 ? first : 0; if n == 0 { continue }
                out.append(part(k, from, from + min(left, n - 1))); left -= n; if left < 0 { return out }
            }
        }
        // The end was not found: better one line than half the page.
        return [part(a.0, first, l[a.0].line.text.count - 1)]
    }
}
