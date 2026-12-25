import ApplicationServices
import Foundation

/// All the words of a web page in reading order, also those scrolled out of view, with the element each letter belongs to.
/// Where a letter stands is asked for only when it is needed, so the page may scroll meanwhile.
final class Script: @unchecked Sendable {
    private var nodes: [AXUIElement] = [], letters: [Character] = [], owner: [Int32] = [], from: [Int32] = [], size: [Int8] = []
    let made = nowMs()
    var count: Int { letters.count }

    init(_ area: AXUIElement, budgetMs: Double = 900) {
        let ks = [kAXRoleAttribute, kAXValueAttribute, kAXChildrenAttribute] as CFArray, t0 = nowMs()
        var stack = [area]
        while let e = stack.popLast(), nowMs() - t0 < budgetMs {
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(e, ks, AXCopyMultipleAttributeOptions(), &raw) == .success, let v = raw as? [AnyObject], v.count == 3 else { continue }
            if v[0] as? String == "AXStaticText" {
                guard let s = v[1] as? String, !s.isEmpty else { continue }
                let n = Int32(nodes.count); nodes.append(e); var at: Int32 = 0
                for c in s { let k = c.utf16.count; if let l = Self.plain(c) { letters.append(l); owner.append(n); from.append(at); size.append(Int8(min(k, 100))) }; at += Int32(k) }
            } else if let c = v[2] as? [AXUIElement] { stack += c.reversed() }
        }
    }
    /// Only letters and digits count: signs and spaces are written differently every time.
    private static func plain(_ c: Character) -> Character? { c.isLetter || c.isNumber ? c.lowercased().first : nil }
    static func bare(_ s: String) -> [Character] { s.compactMap(plain) }
    private func places(_ p: [Character], after i: Int, within n: Int = .max, most: Int = 40) -> [Int] {
        guard let first = p.first, letters.count >= p.count else { return [] }
        var out: [Int] = []; let end = n == .max ? letters.count - p.count : min(letters.count - p.count, i + n)
        guard i <= end else { return [] }
        for k in i...end where letters[k] == first { var j = 1; while j < p.count, letters[k + j] == p[j] { j += 1 }; if j == p.count { out.append(k); if out.count >= most { break } } }
        return out
    }
    /// The lines a passage stands on, from its first words to its last, in points of the screen as it is now, and the element it begins in.
    /// Where the same words come more than once, the place that is in view counts.
    func lines(_ a: String, _ b: String, view: CGRect) -> (rects: [CGRect], node: AXUIElement, at: Double)? {
        let p = Self.bare(a), q = Self.bare(b)
        guard p.count >= 2 else { return nil }
        var spans: [(Int, Int)] = []
        for i in places(p, after: 0) {
            if q.isEmpty { spans.append((i, i + p.count)) }
            else if let j = places(q, after: i, within: 900, most: 1).first { spans.append((i, max(i + p.count, j + q.count))) }
        }
        guard !spans.isEmpty else { return nil }
        let pick = spans.count == 1 ? spans[0] : spans.first { s in box(s.0, s.0 + 1).map { view.contains(CGPoint(x: $0.midX, y: $0.midY)) } ?? false } ?? spans[0]
        var parts: [CGRect] = [], i = pick.0
        while i < pick.1 { var j = i; while j < pick.1, owner[j] == owner[i] { j += 1 }; let l = split(i, j); if l.isEmpty { return nil }; parts += l; i = j }
        // Pieces side by side, such as a link within the sentence, are one line.
        var out: [CGRect] = []
        for r in parts.sorted(by: { ($0.minY, $0.minX) < ($1.minY, $1.minX) }) {
            if let k = out.lastIndex(where: { min($0.maxY, r.maxY) - max($0.minY, r.minY) > 0.5 * min($0.height, r.height) }) { out[k] = out[k].union(r) } else { out.append(r) }
        }
        return out.isEmpty ? nil : (out, nodes[Int(owner[pick.0])], Double(pick.0) / Double(letters.count))
    }
    private func box(_ i: Int, _ j: Int) -> CGRect? {
        let e = nodes[Int(owner[i])], whole = AX.rect(e)
        var r = CFRange(location: Int(from[i]), length: Int(from[j - 1]) + Int(size[j - 1]) - Int(from[i])), o: CFTypeRef?, g = CGRect.zero
        guard whole.width > 0.5, whole.height > 2 else { return nil }
        if let v = AXValueCreate(.cfRange, &r), AXUIElementCopyParameterizedAttributeValue(e, "AXBoundsForRange" as CFString, v, &o) == .success, let o, CFGetTypeID(o) == AXValueGetTypeID(), AXValueGetValue(o as! AXValue, .cgRect, &g), g.width > 0.5, g.height > 2,
           whole.insetBy(dx: -5, dy: -5).contains(CGPoint(x: g.midX, y: g.midY)), g.height < whole.height + 8, g.width < whole.width + 12 { return g }
        // About one text in twelve, in buttons and the like, Safari places somewhere else altogether. The element itself is where it says,
        // and on a single line the rest can be worked out.
        guard whole.height < 40 else { return nil }
        let all = AX.str(e, kAXValueAttribute) as NSString, wide = { (s: String) in s.reduce(0.0) { $0 + ($1.isASCII ? 1 : 1.9) } }
        guard r.location + r.length <= all.length else { return nil }
        let sum = max(1, wide(all as String)), a = wide(all.substring(to: r.location)) / sum, b = wide(all.substring(with: NSRange(location: r.location, length: r.length))) / sum
        return CGRect(x: whole.minX + whole.width * a, y: whole.minY, width: whole.width * b, height: whole.height)
    }
    /// One box for each line: halved until it is no taller than a single letter.
    private func split(_ i: Int, _ j: Int) -> [CGRect] {
        guard i < j, let b = box(i, j), let one = box(i, i + 1) else { return [] }
        if j - i < 2 || b.height <= one.height * 1.5 { return [b] }
        let m = (i + j) / 2; return split(i, m) + split(m, j)
    }

    #if DEV
    static func audit(_ page: AXUIElement) -> [String: Any] {
        func ask(_ e: AXUIElement, _ k: String, _ v: CFTypeRef) -> CFTypeRef? { var o: CFTypeRef?; return AXUIElementCopyParameterizedAttributeValue(e, k as CFString, v, &o) == .success ? o : nil }
        func rect(_ v: CFTypeRef?) -> CGRect? { guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }; var g = CGRect.zero; return AXValueGetValue(v as! AXValue, .cgRect, &g) ? g : nil }
        func off(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.midX - b.midX) > 6 || abs(a.midY - b.midY) > 6 }
        let s = Script(page, budgetMs: 3000); var n = 0, bad = 0, badMark = 0, part = 0, odd: [String] = [], t1 = 0.0, t2 = 0.0
        for e in s.nodes.prefix(700) {
            let v = AX.str(e, kAXValueAttribute) as NSString, f = AX.rect(e); guard f.width > 4, f.height > 4, v.length > 1 else { continue }
            n += 1; var c = CFRange(location: 0, length: v.length); var t = nowMs()
            let a = rect(ask(e, "AXBoundsForRange", AXValueCreate(.cfRange, &c)!)); t1 += nowMs() - t
            if a.map({ off($0, f) }) ?? true { bad += 1; if odd.count < 8 { odd.append("\((v as String).prefix(18)) 元素\(Int(f.minX)),\(Int(f.minY)) 按字\(a.map { "\(Int($0.minX)),\(Int($0.minY))" } ?? "无")") } }
            t = nowMs()
            if let whole = ask(page, "AXTextMarkerRangeForUIElement", e), let x = ask(page, "AXStartTextMarkerForTextMarkerRange", whole), let i = ask(page, "AXIndexForTextMarker", x) as? Int,
               let p = ask(page, "AXTextMarkerForIndex", i as CFNumber), let q = ask(page, "AXTextMarkerForIndex", (i + v.length) as CFNumber), let g = ask(page, "AXTextMarkerRangeForUnorderedTextMarkers", [p, q] as CFArray) {
                part += 1; if rect(ask(page, "AXBoundsForTextMarkerRange", g)).map({ off($0, f) }) ?? true { badMark += 1 }
            }
            t2 += nowMs() - t
        }
        return ["nodes": n, "bad": bad, "marker_asked": part, "marker_bad": badMark, "ms_each": t1 / Double(max(1, n)), "marker_ms_each": t2 / Double(max(1, n)), "odd": odd]
    }
    #endif
}
