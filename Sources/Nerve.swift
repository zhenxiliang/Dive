import CoreGraphics
import Foundation

/// A reflex written by the model for the scene at hand: when this is seen, do that. Nothing here knows about any game or app.
/// The app only offers what a body offers: seeing a shape, noticing a change, reading a number, and hands to act with.
struct Nerve {
    enum Side: Equatable { case value(Double); case other(String, Double) }
    enum Cond {
        /// A shape is somewhere in view, or in one part of it, or on one side of a line or of another shape.
        case see(String, CGRect?, [(String, Side)])
        case gone(String, CGRect?)
        /// A shape recorded in one place looks there as it did then: lit up, ready, switched on.
        case like(String)
        /// Something came into this part of the picture, or it changed.
        case change(CGRect)
        /// Nothing has moved there for a while.
        case still(CGRect, Double)
        case text(String)
        case number(CGRect, String, Double)
        case every(Double)
    }
    let name: String, when: [Cond], acts: [String], rest: Double, once: Bool
    var reads: Bool { when.contains { if case .text = $0 { return true }; if case .number = $0 { return true }; return false } }

    /// reflex "name" when <condition> [and <condition>…] [rest 300] [once] do <command> [; <command>…]
    static func parse(_ line: String) -> (Nerve?, String) {
        // " do " outside quotes divides what to watch for from what to do.
        var q = false, cut: String.Index?, i = line.startIndex
        while i < line.endIndex { if line[i] == "\"" { q.toggle() } else if !q, line[i...].hasPrefix(" do ") { cut = i; break }; i = line.index(after: i) }
        guard let cut, let t = Parser.tokens(String(line[..<cut])), t.count >= 4, t[0].text.lowercased() == "reflex", t[2].text.lowercased() == "when" else { return (nil, "写法：reflex \"名字\" when 条件 do 动作") }
        var acts: [String] = [], cur = "", inQ = false
        for c in line[line.index(cut, offsetBy: 4)...] { if c == "\"" { inQ.toggle() }; if !inQ, c == ";" || c == "；" { acts.append(cur); cur = "" } else { cur.append(c) } }
        acts.append(cur); acts = acts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !acts.isEmpty, acts.count <= 6 else { return (nil, "do 后面要写 1 到 6 个动作，用分号隔开") }
        var conds: [Cond] = [], rest = -1.0, once = false, k = 3
        func num(_ n: Int) -> Double? { n < t.count && !t[n].quoted ? Double(t[n].text) : nil }
        func box(_ n: Int) -> CGRect? { guard let a = num(n), let b = num(n + 1), let c = num(n + 2), let d = num(n + 3), c > 0, d > 0, a >= -1, b >= -1, a + c <= 1002, b + d <= 1002 else { return nil }; return CGRect(x: a, y: b, width: c, height: d) }
        while k < t.count {
            switch t[k].text.lowercased() {
            case "and": k += 1
            case "once": once = true; k += 1
            case "rest": guard let v = num(k + 1), v >= 0 else { return (nil, "rest 后面写毫秒数") }; rest = v; k += 2
            case "see", "gone":
                let see = t[k].text.lowercased() == "see"; guard k + 1 < t.count else { return (nil, "see 后面写图案的名字") }
                let n = t[k + 1].text; k += 2; var r: CGRect?, side: [(String, Side)] = []
                while k < t.count, ["in", "above", "below", "leftof", "rightof"].contains(t[k].text.lowercased()) {
                    let w = t[k].text.lowercased()
                    if w == "in" { guard let b = box(k + 1) else { return (nil, "in 后面写区域：左 上 宽 高，0 到 1000") }; r = b; k += 5; continue }
                    guard k + 1 < t.count else { return (nil, "\(w) 后面写数字或另一个图案的名字") }
                    if let v = num(k + 1) { side.append((w, .value(v))); k += 2 }
                    else { let o = t[k + 1].text; k += 2; var d = 0.0; if let v = num(k), t[k].text.hasPrefix("+") || t[k].text.hasPrefix("-") { d = v; k += 1 }; side.append((w, .other(o, d))) }
                }
                conds.append(see ? .see(n, r, side) : .gone(n, r))
            case "like": guard k + 1 < t.count else { return (nil, "like 后面写图案的名字") }; conds.append(.like(t[k + 1].text)); k += 2
            case "change": guard let b = box(k + 1) else { return (nil, "change 后面写区域：左 上 宽 高，0 到 1000") }; conds.append(.change(b)); k += 5
            case "still": guard let b = box(k + 1) else { return (nil, "still 后面写区域：左 上 宽 高") }; k += 5; var ms = 600.0; if let v = num(k) { ms = v; k += 1 }; conds.append(.still(b, ms))
            case "text": guard k + 1 < t.count, !t[k + 1].text.isEmpty else { return (nil, "text 后面写要等的字") }; conds.append(.text(t[k + 1].text)); k += 2
            case "number":
                guard let b = box(k + 1), k + 6 < t.count, [">=", "<=", ">", "<", "="].contains(t[k + 5].text), let v = num(k + 6) else { return (nil, "写法：number 左 上 宽 高 >= 100") }
                conds.append(.number(b, t[k + 5].text, v)); k += 7
            case "every": guard let v = num(k + 1), v >= 50 else { return (nil, "every 后面写毫秒数，至少 50") }; conds.append(.every(v)); k += 2
            default: return (nil, "不认识的条件：\(t[k].text)。可用 see gone like change still text number every，用 and 连接")
            }
        }
        guard !conds.isEmpty else { return (nil, "when 后面要写条件") }
        return (Nerve(name: t[1].text, when: conds, acts: acts, rest: rest < 0 ? 160 : rest, once: once), "")
    }

    typealias Small = Reflex.Small
    struct Shape { let px: Reflex.Pattern, home: CGPoint }
    /// Where a shape is, as fractions of the picture, best first.
    static func find(_ p: Reflex.Pattern, in s: Small, _ r: CGRect? = nil, limit most: Int = 6) -> [CGPoint] {
        let b = r ?? CGRect(x: 0, y: 0, width: 1000, height: 1000), x0 = max(0, Int(b.minX / 1000 * Double(s.w)) - (r == nil ? 0 : p.w / 2)), x1 = min(s.w - p.w, Int(b.maxX / 1000 * Double(s.w)) - (r == nil ? p.w : p.w / 2))
        let y0 = max(0, Int(b.minY / 1000 * Double(s.h)) - (r == nil ? 0 : p.h / 2)), y1 = min(s.h - p.h, Int(b.maxY / 1000 * Double(s.h)) - (r == nil ? p.h : p.h / 2))
        guard x0 <= x1, y0 <= y1 else { return [] }
        let top = p.w * p.h * 3 * 26, mid = (p.h / 2 * p.w + p.w / 2) * 3
        var hits: [(Int, Int, Int)] = []
        s.px.withUnsafeBufferPointer { a in p.px.withUnsafeBufferPointer { q in
            for y in y0...y1 { for x in x0...x1 {
                let c = ((y + p.h / 2) * s.w + x + p.w / 2) * 3
                if abs(Int(a[c]) - Int(q[mid])) + abs(Int(a[c + 1]) - Int(q[mid + 1])) + abs(Int(a[c + 2]) - Int(q[mid + 2])) > 110 { continue }
                var d = 0
                for v in 0..<p.h { let i = ((y + v) * s.w + x) * 3, j = v * p.w * 3; for u in 0..<(p.w * 3) { d += abs(Int(a[i + u]) - Int(q[j + u])) }; if d > top { break } }
                if d <= top { hits.append((d, x + p.w / 2, y + p.h / 2)) }
            } }
        } }
        var kept: [(Int, Int, Int)] = []
        for h in hits.sorted(by: { $0.0 < $1.0 }) where kept.count < most && kept.allSatisfy({ abs($0.1 - h.1) > p.w / 2 || abs($0.2 - h.2) > p.h / 2 }) { kept.append(h) }
        return kept.map { CGPoint(x: (Double($0.1) + 0.5) / Double(s.w), y: (Double($0.2) + 0.5) / Double(s.h)) }
    }
    /// How much of a part of the picture differs between two moments, 0 to 1.
    static func moved(_ a: Small, _ b: Small, _ r: CGRect) -> Double {
        guard a.w == b.w, a.h == b.h else { return 0 }
        let x0 = max(0, Int(r.minX / 1000 * Double(a.w))), x1 = min(a.w - 1, Int(r.maxX / 1000 * Double(a.w))), y0 = max(0, Int(r.minY / 1000 * Double(a.h))), y1 = min(a.h - 1, Int(r.maxY / 1000 * Double(a.h)))
        guard x0 <= x1, y0 <= y1 else { return 0 }
        let st = max(1, Int((Double((x1 - x0 + 1) * (y1 - y0 + 1)) / 900).squareRoot())); var n = 0, all = 0
        for y in stride(from: y0, through: y1, by: st) { for x in stride(from: x0, through: x1, by: st) {
            let i = (y * a.w + x) * 3; all += 1
            if abs(Int(a.px[i]) - Int(b.px[i])) + abs(Int(a.px[i + 1]) - Int(b.px[i + 1])) + abs(Int(a.px[i + 2]) - Int(b.px[i + 2])) > 60 { n += 1 }
        } }
        return all == 0 ? 0 : Double(n) / Double(all)
    }
    /// What one look at the picture has to go by.
    struct Sight { let now: Small, at: Double, base: Small?, past: [LiveView.Glimpse], shapes: [String: Shape], words: [Effects.Word], last: Double }
    /// Whether everything asked for holds, and where the thing seen is.
    func holds(_ s: Sight) -> (Bool, [CGPoint]) {
        var at: [CGPoint] = []
        for c in when {
            switch c {
            case .see(let n, let r, let sides):
                guard let p = s.shapes[n] else { return (false, []) }
                var hit = Self.find(p.px, in: s.now, r)
                for (w, v) in sides {
                    var line = 0.0
                    switch v { case .value(let x): line = x / 1000; case .other(let o, let d): guard let q = s.shapes[o], let f = Self.find(q.px, in: s.now, limit: 1).first else { return (false, []) }; line = (w == "above" || w == "below" ? f.y : f.x) + d / 1000 }
                    hit = hit.filter { w == "above" ? $0.y < line : w == "below" ? $0.y > line : w == "leftof" ? $0.x < line : $0.x > line }
                }
                if hit.isEmpty { return (false, []) }; if at.isEmpty { at = hit }
            case .gone(let n, let r): guard let p = s.shapes[n], Self.find(p.px, in: s.now, r, limit: 1).isEmpty else { return (false, []) }
            case .like(let n):
                guard let p = s.shapes[n] else { return (false, []) }
                let k = 3000 / Double(s.now.w), r = CGRect(x: p.home.x * 1000 - k, y: p.home.y * 1000 - k * Double(s.now.w) / Double(s.now.h), width: 2 * k, height: 2 * k * Double(s.now.w) / Double(s.now.h))
                guard let f = Self.find(p.px, in: s.now, r, limit: 1).first else { return (false, []) }; if at.isEmpty { at = [f] }
            case .change(let r): guard let b = s.base, Self.moved(b, s.now, r) > 0.10 else { return (false, []) }; if at.isEmpty { at = [CGPoint(x: r.midX / 1000, y: r.midY / 1000)] }
            case .still(let r, let ms): guard let f = s.past.first, s.at - f.at >= ms * 0.8, s.past.filter({ s.at - $0.at <= ms }).allSatisfy({ Self.moved($0.look, s.now, r) < 0.02 }) else { return (false, []) }
            case .text(let t): let f = t.folded; guard let w = s.words.first(where: { $0.text.folded.contains(f) }) else { return (false, []) }; if at.isEmpty { at = [CGPoint(x: Double(w.x) / 1000, y: Double(w.y) / 1000)] }
            case .number(let r, let op, let v):
                guard let n = s.words.filter({ r.insetBy(dx: -8, dy: -8).contains(CGPoint(x: $0.x, y: $0.y)) }).compactMap({ AX.figures($0.text).first.flatMap(Double.init) }).first else { return (false, []) }
                guard op == ">=" ? n >= v : op == "<=" ? n <= v : op == ">" ? n > v : op == "<" ? n < v : n == v else { return (false, []) }
            case .every(let ms): guard s.at - s.last >= ms else { return (false, []) }
            }
        }
        return (true, at)
    }
    /// "click it 0 -40" → "click 512 260": `it` is where the thing was found.
    static func fill(_ act: String, _ at: CGPoint?) -> String? {
        guard let r = act.range(of: #"(?<![\w"])it(\s+(-?\d+)\s+(-?\d+))?(?![\w"])"#, options: .regularExpression) else { return act }
        guard let at else { return nil }
        let n = act[r].split(separator: " ").compactMap { Double($0) }
        let x = min(999, max(1, at.x * 1000 + (n.count == 2 ? n[0] : 0))), y = min(999, max(1, at.y * 1000 + (n.count == 2 ? n[1] : 0)))
        return act.replacingCharacters(in: r, with: "\(Int(x.rounded())) \(Int(y.rounded()))")
    }
}
