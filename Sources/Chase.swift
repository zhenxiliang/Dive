import CoreGraphics
import Foundation

/// Between the picture the model saw and the click it asks for, half a second or more goes by. What moves is no longer there.
/// The model says what to click; where that is at the moment of the click is worked out here, from the live picture, without sending anything.
enum Chase {
    typealias Small = Reflex.Small
    /// The thing itself, free of its background: points relative to its centre, with their colours.
    struct Look { let dots: [(x: Int, y: Int, r: Int, g: Int, b: Int)] }
    struct Spot: Equatable { var x: Double, y: Double }
    nonisolated(unsafe) static var on = true
    /// How long a click takes to arrive, plus how old the newest picture already is.
    nonisolated(unsafe) static var lead = 25.0

    @inline(__always) private static func gap(_ a: Small, _ i: Int, _ b: Small, _ j: Int) -> Int {
        abs(Int(a.px[i]) - Int(b.px[j])) + abs(Int(a.px[i + 1]) - Int(b.px[j + 1])) + abs(Int(a.px[i + 2]) - Int(b.px[j + 2]))
    }
    /// What was at the spot and has since left it. Nil when nothing there has changed.
    static func pick(_ was: Small, _ now: Small, at x: Int, _ y: Int, reach: Int = 24, slack: Int = 9) -> (look: Look, at: Spot)? {
        guard was.w == now.w, was.h == now.h, was.w > 0 else { return nil }
        let x0 = max(0, x - reach), x1 = min(was.w - 1, x + reach), y0 = max(0, y - reach), y1 = min(was.h - 1, y + reach)
        guard x0 < x1, y0 < y1 else { return nil }
        let w = x1 - x0 + 1, h = y1 - y0 + 1
        var left = [Bool](repeating: false, count: w * h)
        for v in 0..<h { for u in 0..<w { let i = ((y0 + v) * was.w + x0 + u) * 3; left[v * w + u] = gap(was, i, now, i) > 54 } }
        // The nearest changed point, then everything joined to it.
        var best = (d: slack * slack + 1, i: -1)
        for v in 0..<h { for u in 0..<w where left[v * w + u] { let d = (x0 + u - x) * (x0 + u - x) + (y0 + v - y) * (y0 + v - y); if d < best.d { best = (d, v * w + u) } } }
        guard best.i >= 0 else { return nil }
        var stack = [best.i], part: [Int] = []; left[best.i] = false
        while let i = stack.popLast() {
            part.append(i); let u = i % w, v = i / w
            for (a, b) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where (0..<w).contains(u + a) && (0..<h).contains(v + b) && left[(v + b) * w + u + a] { left[(v + b) * w + u + a] = false; stack.append((v + b) * w + u + a) }
        }
        guard part.count >= 8 else { return nil }
        // Having moved less than its own size, the thing also covers ground nearby. That ground is not part of it: it looks like the surroundings.
        var ring = [0, 0, 0], n = 0
        for u in 0..<w { for v in [0, h - 1] { let i = ((y0 + v) * was.w + x0 + u) * 3; for k in 0..<3 { ring[k] += Int(was.px[i + k]) }; n += 1 } }
        let ground = ring.map { $0 / max(1, n) }
        let own = part.filter { p in let i = ((y0 + p / w) * was.w + x0 + p % w) * 3; return (0..<3).reduce(0) { $0 + abs(Int(was.px[i + $1]) - ground[$1]) } > 54 }
        let use = own.count >= 8 ? own : part
        let cx = use.reduce(0) { $0 + $1 % w } / use.count + x0, cy = use.reduce(0) { $0 + $1 / w } / use.count + y0
        let step = max(1, use.count / 110)
        return (Look(dots: stride(from: 0, to: use.count, by: step).map { k in
            let px = x0 + use[k] % w, py = y0 + use[k] / w, i = (py * was.w + px) * 3
            return (px - cx, py - cy, Int(was.px[i]), Int(was.px[i + 1]), Int(was.px[i + 2]))
        }), Spot(x: Double(cx), y: Double(cy)))
    }
    /// How far from the centre of what is followed to aim. Having moved less than its own width, only its edge stands out, and the spot the model gave is the better middle.
    static func offset(asked: Spot, _ from: Spot, _ to: Spot) -> Spot {
        hypot(to.x - from.x, to.y - from.y) < 16 && hypot(asked.x - from.x, asked.y - from.y) < 12 ? Spot(x: asked.x - from.x, y: asked.y - from.y) : Spot(x: 0, y: 0)
    }
    /// Where it is now, looking around `near` or everywhere.
    static func find(_ l: Look, in s: Small, near: Spot, reach: Int? = nil) -> Spot? {
        let n = l.dots.count, allow = n * 45 / 100
        let cx = Int(near.x.rounded()), cy = Int(near.y.rounded()), r = reach ?? max(s.w, s.h)
        var top = 0, sum = (x: 0.0, y: 0.0, k: 0.0), far = Double.infinity
        s.px.withUnsafeBufferPointer { px in
            for y in max(0, cy - r)...max(0, min(s.h - 1, cy + r)) { for x in max(0, cx - r)...max(0, min(s.w - 1, cx + r)) {
                var miss = 0, k = 0
                for d in l.dots {
                    let u = x + d.x, v = y + d.y
                    if u < 0 || v < 0 || u >= s.w || v >= s.h { miss += 1 } else {
                        let i = (v * s.w + u) * 3
                        if abs(Int(px[i]) - d.r) + abs(Int(px[i + 1]) - d.g) + abs(Int(px[i + 2]) - d.b) > 66 { miss += 1 }
                    }
                    k += 1
                    if miss > allow { break }
                }
                guard miss <= allow else { continue }
                let got = n - miss, away = hypot(Double(x) - near.x, Double(y) - near.y)
                // Of several that look alike, the nearest. Neighbouring fits of the same thing are averaged.
                if got > top + n / 25 || (got >= top - n / 25 && away < far - 6) { top = max(got, top * 9 / 10); sum = (Double(x), Double(y), 1); far = away }
                else if got >= top - n / 50, hypot(Double(x) - sum.x / sum.k, Double(y) - sum.y / sum.k) < 3 { sum = (sum.x + Double(x), sum.y + Double(y), sum.k + 1) }
            } }
        }
        return sum.k > 0 ? Spot(x: sum.x / sum.k, y: sum.y / sum.k) : nil
    }
    /// Whether what is found over there really went there. A button that only changed its colour is still where it was,
    /// and something alike that stood elsewhere all along is not it: where a thing arrives, the picture has changed.
    static func came(_ l: Look, _ was: Small, _ now: Small, from: Spot, to: Spot) -> Bool {
        let d = hypot(to.x - from.x, to.y - from.y)
        if d <= 16 { return true }
        if l.dots.count < 24, d > 40 { return false }
        let x = Int(to.x.rounded()), y = Int(to.y.rounded())
        let new = l.dots.filter { p in let u = x + p.x, v = y + p.y; guard (0..<was.w).contains(u), (0..<was.h).contains(v) else { return false }; let i = (v * was.w + u) * 3; return gap(was, i, now, i) > 54 }.count
        return new * 10 >= l.dots.count * 4
    }
    /// True when the spot now looks like its own surroundings: the thing is off it, not merely changed.
    static func left(_ was: Small, _ now: Small, at p: Spot) -> Bool {
        func mean(_ s: Small, _ a: Int, _ b: Int) -> [Int] {
            var c = [0, 0, 0], n = 0
            for y in max(0, Int(p.y) - b)...min(s.h - 1, Int(p.y) + b) { for x in max(0, Int(p.x) - b)...min(s.w - 1, Int(p.x) + b) {
                let d = max(abs(x - Int(p.x)), abs(y - Int(p.y))); guard d >= a else { continue }
                let i = (y * s.w + x) * 3; for k in 0..<3 { c[k] += Int(s.px[i + k]) }; n += 1
            } }
            return c.map { $0 / max(1, n) }
        }
        func gap(_ s: Small) -> Int { zip(mean(s, 0, 2), mean(s, 14, 18)).reduce(0) { $0 + abs($1.0 - $1.1) } }
        return gap(was) > 70 && gap(now) < 36
    }
    /// Straight-line speed over the last few sightings, in points of the small picture per millisecond.
    static func speed(_ p: [(at: Double, s: Spot)]) -> (x: Double, y: Double) {
        guard let a = p.first, let b = p.last, p.count >= 2, b.at - a.at > 12 else { return (0, 0) }
        let n = Double(p.count), mt = p.reduce(0) { $0 + $1.at } / n, mx = p.reduce(0) { $0 + $1.s.x } / n, my = p.reduce(0) { $0 + $1.s.y } / n
        let d = p.reduce(0) { $0 + ($1.at - mt) * ($1.at - mt) }
        return (p.reduce(0) { $0 + ($1.at - mt) * ($1.s.x - mx) } / d, p.reduce(0) { $0 + ($1.at - mt) * ($1.s.y - my) } / d)
    }
}
