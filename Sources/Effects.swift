import CoreGraphics
import Foundation

/// What an action really did, measured from the picture. This is how the rules of something never seen before are found out:
/// not by what it is called, but by what happens when it is touched.
enum Effects {
    typealias Small = Reflex.Small
    static let cell = 8
    /// Which squares of the picture differ between two moments.
    static func changed(_ a: Small, _ b: Small) -> Set<Int> {
        guard a.w == b.w, a.h == b.h else { return [] }
        let cw = a.w / cell, ch = a.h / cell; var out = Set<Int>()
        for y in 0..<ch { for x in 0..<cw {
            var d = 0
            for v in stride(from: 0, to: cell, by: 2) { for u in stride(from: 0, to: cell, by: 2) {
                let i = ((y * cell + v) * a.w + x * cell + u) * 3
                d += abs(Int(a.px[i]) - Int(b.px[i])) + abs(Int(a.px[i + 1]) - Int(b.px[i + 1])) + abs(Int(a.px[i + 2]) - Int(b.px[i + 2]))
            } }
            if d > 16 * 14 { out.insert(y * 1000 + x) }
        } }
        return out
    }
    static func share(_ s: Set<Int>, _ a: Small) -> Double { Double(s.count) / Double(max(1, (a.w / cell) * (a.h / cell))) }
    /// Joined squares as boxes in thousandths, largest first.
    static func boxes(_ s: Set<Int>, _ a: Small) -> [CGRect] {
        var left = s, out: [(Int, CGRect)] = []
        while let first = left.first {
            var stack = [first], x0 = Int.max, x1 = 0, y0 = Int.max, y1 = 0, n = 0; left.remove(first)
            while let k = stack.popLast() {
                let x = k % 1000, y = k / 1000; n += 1; x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                for dy in -2...2 { for dx in -2...2 { let q = (y + dy) * 1000 + x + dx; if x + dx >= 0, y + dy >= 0, left.remove(q) != nil { stack.append(q) } } }
            }
            let kx = Double(cell) / Double(a.w) * 1000, ky = Double(cell) / Double(a.h) * 1000
            out.append((n, CGRect(x: Double(x0) * kx, y: Double(y0) * ky, width: Double(x1 - x0 + 1) * kx, height: Double(y1 - y0 + 1) * ky)))
        }
        return out.sorted { $0.0 > $1.0 }.map(\.1)
    }
    /// In a few words, for the model. `busy` squares were already changing by themselves.
    static func say(_ a: Small, _ b: Small, busy: Set<Int>) -> String {
        let s = changed(a, b).subtracting(busy)
        if s.isEmpty { return busy.count > 6 ? "除了本来就在动的地方，没有别的变化" : "画面没有任何变化" }
        if share(s, a) > 0.55 { return "整个画面都变了" }
        let b = boxes(s, a)
        return "变化在 " + b.prefix(3).map { r in "(\(Int(r.midX)),\(Int(r.midY)))" + (r.width * r.height > 60_000 ? "一大片" : r.width * r.height < 6000 ? "一小块" : "一块") }.joined(separator: "、") + (b.count > 3 ? " 等 \(b.count) 处" : "")
    }
    struct Word: Equatable { let text: String, x: Int, y: Int }
    /// Counters, scores and messages: what they said before and say now.
    static func news(_ a: [Word], _ b: [Word]) -> String {
        guard !a.isEmpty || !b.isEmpty else { return "" }
        var out: [String] = [], used = Set<Int>()
        for w in b {
            if let i = a.indices.filter({ !used.contains($0) && abs(a[$0].x - w.x) < 28 && abs(a[$0].y - w.y) < 18 }).min(by: { abs(a[$0].x - w.x) < abs(a[$1].x - w.x) }) {
                used.insert(i); if a[i].text.folded != w.text.folded { out.append("「\(a[i].text.clipped(18))」变成「\(w.text.clipped(18))」") }
            } else if !a.contains(where: { $0.text == w.text }) { out.append("出现「\(w.text.clipped(24))」@\(w.x),\(w.y)") }
        }
        let gone = a.indices.filter { i in !used.contains(i) && !b.contains { $0.text == a[i].text } }.map { "「\(a[$0].text.clipped(16))」不见了" }
        // Numbers first: they are what counters and scores are made of.
        let all = out.sorted { $0.contains(where: \.isNumber) && !$1.contains(where: \.isNumber) } + gone
        return all.prefix(6).joined(separator: "；") + (all.count > 6 ? "；还有 \(all.count - 6) 处" : "")
    }
}
