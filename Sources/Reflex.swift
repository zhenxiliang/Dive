import CoreVideo
import Foundation

/// Small pictures and what can be told from them.
enum Reflex {
    struct Pattern { let name: String; let w: Int; let h: Int; let px: [UInt8] }
    static let shrink = 4
    /// True when a small object stood out from its surroundings before the click and blends in afterwards:
    /// it was picked up, as opposed to something being placed, highlighted or toggled.
    static func pickedUp(_ a: Small, _ b: Small, _ v: (x: Int, y: Int, r: Int)) -> Bool {
        func gap(_ s: Small) -> Int {
            var disc = [0, 0, 0], ring = [0, 0, 0], n = 0, m = 0
            let far = v.r * 3
            for y in max(0, v.y - far)...min(s.h - 1, v.y + far) { for x in max(0, v.x - far)...min(s.w - 1, v.x + far) {
                let d = (x - v.x) * (x - v.x) + (y - v.y) * (y - v.y), i = (y * s.w + x) * 3
                if d <= v.r * v.r { for k in 0..<3 { disc[k] += Int(s.px[i + k]) }; n += 1 }
                else if d >= v.r * v.r * 5 && d <= far * far { for k in 0..<3 { ring[k] += Int(s.px[i + k]) }; m += 1 }
            } }
            guard n > 0, m > 0 else { return 0 }
            return (0..<3).reduce(0) { $0 + abs(disc[$1] / n - ring[$1] / m) }
        }
        return gap(a) > 70 && gap(b) < 40
    }
    /// What vanished around a click defines the thing itself: its centre and size, free of the aim error.
    static func vanished(_ a: Small, _ b: Small, near f: CGPoint, reach: Int) -> (x: Int, y: Int, r: Int)? {
        guard a.w == b.w, a.h == b.h else { return nil }
        let cx = Int(f.x * Double(a.w)), cy = Int(f.y * Double(a.h)); var n = 0, sx = 0, sy = 0
        for y in max(0, cy - reach)...min(a.h - 1, cy + reach) { for x in max(0, cx - reach)...min(a.w - 1, cx + reach) {
            let i = (y * a.w + x) * 3
            if abs(Int(a.px[i]) - Int(b.px[i])) + abs(Int(a.px[i + 1]) - Int(b.px[i + 1])) + abs(Int(a.px[i + 2]) - Int(b.px[i + 2])) > 70 { n += 1; sx += x; sy += y }
        } }
        guard n >= 9 else { return nil }
        return (sx / n, sy / n, max(3, min(8, Int((Double(n) / .pi).squareRoot() * 0.68))))
    }
    struct Small {
        let w: Int; let h: Int; let px: [UInt8]
        /// The same place, give or take what moves in it; not another page or level.
        func sameScene(_ o: Small) -> Bool {
            guard w == o.w, h == o.h else { return false }
            var n = 0, all = 0
            for y in stride(from: 1, to: h, by: 6) { for x in stride(from: 1, to: w, by: 6) {
                let i = (y * w + x) * 3; all += 1
                if abs(Int(px[i]) - Int(o.px[i])) + abs(Int(px[i + 1]) - Int(o.px[i + 1])) + abs(Int(px[i + 2]) - Int(o.px[i + 2])) > 100 { n += 1 }
            } }
            return n * 10 < all * 4
        }
        /// How much of the picture, below its toolbar, is one flat colour.
        var blank: Double {
            var n: [Int: Int] = [:], all = 0
            for y in stride(from: h * 15 / 100, to: h, by: 4) { for x in stride(from: 0, to: w, by: 4) { let i = (y * w + x) * 3; n[Int(px[i]) / 6 << 16 | Int(px[i + 1]) / 6 << 8 | Int(px[i + 2]) / 6, default: 0] += 1; all += 1 } }
            return all == 0 ? 0 : Double(n.values.max() ?? 0) / Double(all)
        }
    }
    /// The model names the board and roughly where it is; the lines in the picture say exactly.
    /// Moves each side a little until rows and columns fall on real edges. Nil when the picture shows no such lines.
    static func fit(_ s: Small, rows: Int, cols: Int, box b: [Double]) -> [Double]? {
        guard rows >= 2, cols >= 2, rows <= 24, cols <= 24, b.count == 4, s.w > 40, s.h > 40 else { return nil }
        let W = Double(s.w), H = Double(s.h), x0 = b[0] / 1000 * W, y0 = b[1] / 1000 * H, x1 = b[2] / 1000 * W, y1 = b[3] / 1000 * H
        guard x1 - x0 > Double(cols) * 4, y1 - y0 > Double(rows) * 4 else { return nil }
        /// Edge strength along every column (or row) of pixels, counted where it runs through, so a figure standing about does not pass for a line.
        func profile(_ across: Bool) -> [Double] {
            let n = across ? s.w : s.h, from = Int(max(1, across ? y0 : x0)), to = Int(min(across ? H - 2 : W - 2, across ? y1 : x1))
            guard to - from > 8 else { return [] }
            return (0..<n).map { k in
                guard k > 0, k < n - 1 else { return 0 }
                var hit = 0
                for j in stride(from: from, to: to, by: 2) {
                    let a = across ? (j * s.w + k - 1) * 3 : ((k - 1) * s.w + j) * 3, c = across ? (j * s.w + k + 1) * 3 : ((k + 1) * s.w + j) * 3
                    if abs(Int(s.px[a]) - Int(s.px[c])) + abs(Int(s.px[a + 1]) - Int(s.px[c + 1])) + abs(Int(s.px[a + 2]) - Int(s.px[c + 2])) > 22 { hit += 1 }
                }
                return Double(hit) / Double((to - from) / 2)
            }
        }
        func side(_ g: [Double], _ a: Double, _ b: Double, _ n: Int, _ size: Double) -> (Double, Double)? {
            guard !g.isEmpty else { return nil }
            func score(_ a: Double, _ b: Double) -> Double {
                var t = 0.0
                for k in 0...n { let c = Int((a + (b - a) * Double(k) / Double(n)).rounded()); if c < 0 || c >= g.count { t += k == 0 || k == n ? 0.25 : 0; continue }; t += max(g[c], c > 0 ? g[c - 1] : 0, c + 1 < g.count ? g[c + 1] : 0) * (k == 0 || k == n ? 0.6 : 1) }
                return t / Double(n + 1)
            }
            let was = score(a, b), cell = (b - a) / Double(n), reach = min(cell * 0.75, size * 0.11)
            var best = (was, a, b)
            var i = -reach; while i <= reach { var j = -reach; while j <= reach {
                let p = a + i, q = b + j, v = score(p, q) - 0.0003 * (abs(i) + abs(j))
                if v > best.0 { best = (v, p, q) }
                j += 0.5 }; i += 0.5 }
            let mean = g.reduce(0, +) / Double(g.count)
            guard best.0 > max(0.3, mean * 1.8) else { return nil }
            // Then to a fraction of a point, in the middle of all fits that are equally good.
            func exact(_ a: Double, _ b: Double) -> Double {
                (0...n).reduce(0) { t, k in
                    let z = a + (b - a) * Double(k) / Double(n), f = Int(z.rounded(.down)), u = z - Double(f)
                    return t + ((0..<g.count).contains(f) ? g[f] * (1 - u) : 0) + ((0..<g.count).contains(f + 1) ? g[f + 1] * u : 0)
                }
            }
            var top = -1.0, sum = (a: 0.0, b: 0.0, k: 0.0)
            for i in -16...16 { for j in -16...16 {
                let p = best.1 + Double(i) / 4, q = best.2 + Double(j) / 4, v = exact(p, q)
                if v > top + 0.02 { top = v; sum = (p, q, 1) } else if v > top - 0.02 { sum = (sum.a + p, sum.b + q, sum.k + 1) }
            } }
            return (sum.a / sum.k + 0.5, sum.b / sum.k + 0.5)
        }
        let h = side(profile(true), x0, x1, cols, W), v = side(profile(false), y0, y1, rows, H)
        guard h != nil || v != nil else { return nil }
        return [(h?.0 ?? x0) / W * 1000, (v?.0 ?? y0) / H * 1000, (h?.1 ?? x1) / W * 1000, (v?.1 ?? y1) / H * 1000]
    }
    /// Averaged-down RGB copy of a frame.
    static func small(_ pb: CVPixelBuffer) -> Small? {
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let k = shrink, w = CVPixelBufferGetWidth(pb) / k, h = CVPixelBufferGetHeight(pb) / k, row = CVPixelBufferGetBytesPerRow(pb)
        var out = [UInt8](repeating: 0, count: w * h * 3)
        out.withUnsafeMutableBufferPointer { o in
            for y in 0..<h { for x in 0..<w {
                var r = 0, g = 0, b = 0
                for dy in [0, 2] { let p = base + (y * k + dy) * row + x * k * 4; for dx in [0, 8] { b += Int(p[dx]); g += Int(p[dx + 1]); r += Int(p[dx + 2]) } }
                let i = (y * w + x) * 3
                o[i] = UInt8(r / 4); o[i + 1] = UInt8(g / 4); o[i + 2] = UInt8(b / 4)
            } }
        }
        return Small(w: w, h: h, px: out)
    }
    static func cut(_ s: Small, _ cx: Int, _ cy: Int, _ r: Int, _ name: String) -> Pattern? {
        let x0 = cx - r, y0 = cy - r, n = r * 2 + 1
        guard x0 >= 0, y0 >= 0, x0 + n <= s.w, y0 + n <= s.h else { return nil }
        var px = [UInt8](); px.reserveCapacity(n * n * 3)
        for y in 0..<n { let i = ((y0 + y) * s.w + x0) * 3; px += s.px[i..<(i + n * 3)] }
        // A flat patch would match everywhere.
        let mean = px.reduce(0) { $0 + Int($1) } / px.count
        guard px.reduce(0, { $0 + abs(Int($1) - mean) }) / px.count > 9 else { return nil }
        return Pattern(name: name, w: n, h: n, px: px)
    }
    /// Mean colour difference of a patch between two frames; tells whether a click changed anything there.
    static func differs(_ a: Small, _ b: Small, at f: CGPoint, radius r: Int = 9, over k0: Double = 5) -> Bool {
        guard a.w == b.w, a.h == b.h else { return true }
        let cx = Int(f.x * Double(a.w)), cy = Int(f.y * Double(a.h)); var d = 0, n = 0
        for y in max(0, cy - r)...min(a.h - 1, cy + r) { for x in max(0, cx - r)...min(a.w - 1, cx + r) { let i = (y * a.w + x) * 3; for k in 0..<3 { d += abs(Int(a.px[i + k]) - Int(b.px[i + k])) }; n += 3 } }
        return n > 0 && Double(d) / Double(n) > k0
    }
}
