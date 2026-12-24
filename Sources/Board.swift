import CoreImage
import Foundation
import Vision

/// Reads a grid the way a person glances over one: which squares look the same, and what is written in them.
/// It knows nothing of any game, table or calendar; it says only what is there.
@MainActor final class Board {
    struct Kind { let tag: String, px: [UInt8], look: String; var text = "" }
    let rows: Int, cols: Int, box: [Double]
    private(set) var kinds: [Kind] = []
    private(set) var table: [[String]] = []
    init(rows: Int, cols: Int, box: [Double]) { self.rows = rows; self.cols = cols; self.box = box }
    nonisolated static let side = 8

    func read(_ pb: CVPixelBuffer) async -> [[String]] {
        let (r, c, b) = (rows, cols, box), cells = await Task.detached(priority: .userInitiated) { Self.sample(pb, r, c, b) }.value
        guard cells.count == rows * cols else { return table }
        var at: [Int] = [], fresh: [(kind: Int, cell: Int)] = []
        if kinds.count > 40 { kinds = [] }
        for (i, px) in cells.enumerated() {
            if let k = kinds.firstIndex(where: { Self.same($0.px, px) }) { at.append(k); continue }
            let n = kinds.count; kinds.append(Kind(tag: n < 26 ? String(UnicodeScalar(UInt8(65 + n))) : "Z\(n - 25)", px: px, look: Self.name(px))); at.append(n)
            if !Self.flat(px) { fresh.append((n, i)) }
        }
        if !fresh.isEmpty {
            let f = fresh, t = await Task.detached(priority: .userInitiated) { Self.written(pb, f.map(\.cell), r, c, b) }.value
            for (k, s) in zip(f.map(\.kind), t) where k < kinds.count { kinds[k].text = s }
        }
        table = (0..<rows).map { y in (0..<cols).map { x in let k = kinds[at[y * cols + x]]; return k.text.isEmpty ? k.tag : k.text } }
        return table
    }
    /// The table in words, with what each letter stands for.
    func say(_ name: String) -> String {
        guard !table.isEmpty else { return "\(name) \(rows) 行 \(cols) 列" }
        let used = Set(table.joined()), key = kinds.filter { $0.text.isEmpty && used.contains($0.tag) }.map { "\($0.tag) \($0.look)" }.joined(separator: "，")
        return "\(name)" + (key.isEmpty ? "" : "（\(key)）") + "\n" + table.enumerated().map { "\($0.offset + 1): " + $0.element.joined(separator: " ") }.joined(separator: "\n")
    }

    nonisolated private static func frame(_ i: Int, _ rows: Int, _ cols: Int, _ b: [Double], _ W: Double, _ H: Double, inset: Double) -> CGRect {
        let w = (b[2] - b[0]) / 1000 * W / Double(cols), h = (b[3] - b[1]) / 1000 * H / Double(rows)
        return CGRect(x: b[0] / 1000 * W + Double(i % cols) * w, y: b[1] / 1000 * H + Double(i / cols) * h, width: w, height: h).insetBy(dx: w * inset, dy: h * inset)
    }
    /// The middle of every square, as eight by eight patches.
    nonisolated private static func sample(_ pb: CVPixelBuffer, _ rows: Int, _ cols: Int, _ b: [Double]) -> [[UInt8]] {
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let W = CVPixelBufferGetWidth(pb), H = CVPixelBufferGetHeight(pb), line = CVPixelBufferGetBytesPerRow(pb), n = side
        return (0..<rows * cols).map { i in
            let f = frame(i, rows, cols, b, Double(W), Double(H), inset: 0.16); var out = [UInt8](); out.reserveCapacity(n * n * 3)
            for v in 0..<n { for u in 0..<n {
                let x0 = Int(f.minX + f.width * Double(u) / Double(n)), x1 = max(x0 + 1, Int(f.minX + f.width * Double(u + 1) / Double(n))), y0 = Int(f.minY + f.height * Double(v) / Double(n)), y1 = max(y0 + 1, Int(f.minY + f.height * Double(v + 1) / Double(n)))
                var s = (0, 0, 0), k = 0
                for y in y0..<y1 where y >= 0 && y < H { let p = base + y * line; for x in x0..<x1 where x >= 0 && x < W { s.0 += Int(p[x * 4 + 2]); s.1 += Int(p[x * 4 + 1]); s.2 += Int(p[x * 4]); k += 1 } }
                k = max(1, k); out.append(UInt8(s.0 / k)); out.append(UInt8(s.1 / k)); out.append(UInt8(s.2 / k))
            } }
            return out
        }
    }
    nonisolated static func same(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        var sum = 0, off = 0
        for i in stride(from: 0, to: a.count, by: 3) { let d = abs(Int(a[i]) - Int(b[i])) + abs(Int(a[i + 1]) - Int(b[i + 1])) + abs(Int(a[i + 2]) - Int(b[i + 2])); sum += d; if d > 75 { off += 1 } }
        return sum / (a.count / 3) < 30 && off < 4
    }
    nonisolated static func flat(_ a: [UInt8]) -> Bool {
        for c in 0..<3 { var lo = 255, hi = 0; for i in stride(from: c, to: a.count, by: 3) { lo = min(lo, Int(a[i])); hi = max(hi, Int(a[i])) }; if hi - lo > 26 { return false } }
        return true
    }
    /// A plain name for the colour that fills most of it.
    nonisolated static func name(_ a: [UInt8]) -> String {
        var n: [Int: (Int, Int, Int, Int)] = [:]
        for i in stride(from: 0, to: a.count, by: 3) { let (r, g, b) = (Int(a[i]), Int(a[i + 1]), Int(a[i + 2])), k = r / 40 * 100 + g / 40 * 10 + b / 40, o = n[k] ?? (0, 0, 0, 0); n[k] = (o.0 + 1, o.1 + r, o.2 + g, o.3 + b) }
        func word(_ m: (Int, Int, Int, Int)) -> String {
            let r = Double(m.1 / m.0), g = Double(m.2 / m.0), b = Double(m.3 / m.0), hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
            if d < 24 { return hi > 225 ? "白" : hi > 175 ? "浅灰" : hi > 95 ? "灰" : hi > 45 ? "深灰" : "黑" }
            var h = hi == r ? (g - b) / d : hi == g ? 2 + (b - r) / d : 4 + (r - g) / d; h = (h * 60 + 360).truncatingRemainder(dividingBy: 360)
            let c = h < 15 || h >= 340 ? "红" : h < 42 ? "橙" : h < 68 ? "黄" : h < 165 ? "绿" : h < 195 ? "青" : h < 255 ? "蓝" : h < 290 ? "紫" : "粉"
            return (d / hi < 0.3 ? "浅" : hi < 110 ? "深" : "") + c
        }
        let top = n.values.sorted { $0.0 > $1.0 }; guard let a0 = top.first else { return "" }
        let w0 = word(a0), w1 = top.dropFirst().first { word($0) != w0 && $0.0 >= 5 }.map(word)
        return flat(a) ? w0 : w1.map { "\(w0)底带\($0)" } ?? "\(w0)底带图案"
    }
    /// The squares put one under the other and read in one go, so neighbours never run together.
    nonisolated private static func written(_ pb: CVPixelBuffer, _ cells: [Int], _ rows: Int, _ cols: Int, _ b: [Double]) -> [String] {
        let img = CIImage(cvPixelBuffer: pb), W = img.extent.width, H = img.extent.height, cell = 96.0, gap = 40.0, n = cells.count
        let wide = 420.0, tall = Double(n) * (cell + gap) + gap
        var sheet = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: wide, height: tall))
        for (k, i) in cells.enumerated() {
            let f = frame(i, rows, cols, b, W, H, inset: 0.08), r = CGRect(x: f.minX, y: H - f.maxY, width: f.width, height: f.height), s = cell / max(1, r.height)
            let y = tall - gap - cell - Double(k) * (cell + gap)
            sheet = img.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY)).transformed(by: CGAffineTransform(scaleX: s, y: s)).transformed(by: CGAffineTransform(translationX: (wide - r.width * s) / 2, y: y)).composited(over: sheet)
        }
        let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.usesLanguageCorrection = false; q.recognitionLanguages = ["zh-Hans", "en-US"]; q.minimumTextHeight = 0
        try? VNImageRequestHandler(ciImage: sheet, options: [:]).perform([q])
        var out = [String](repeating: "", count: n)
        for o in q.results ?? [] {
            guard let t = o.topCandidates(1).first, t.confidence >= 0.3 else { continue }
            let k = Int((tall - o.boundingBox.midY * tall - gap / 2) / (cell + gap)), s = t.string.filter { $0.isLetter || $0.isNumber || "+-×÷=.%".contains($0) }
            if out.indices.contains(k), !s.isEmpty, s.count <= 8 { out[k] += s }
        }
        return out
    }
}
