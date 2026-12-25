import ApplicationServices
import Foundation

/// A field for a time or a date, which the system shows as a row of small parts: hour, minutes, morning or afternoon. Shown and filled in as
/// the one field it is for a person. Left with one part empty, the form counts it as empty, though it looks finished.
enum Moment {
    enum Part { case year, month, day, hour, minute, second, half }
    private static func part(_ e: AXUIElement) -> Part? {
        let n = (AX.str(e, kAXTitleAttribute) + AX.str(e, kAXDescriptionAttribute)).lowercased()
        for (p, l) in [(Part.year, ["year", "年"]), (.month, ["month", "月"]), (.minute, ["minute", "分"]), (.second, ["second", "秒"]), (.hour, ["hour", "时", "時"]), (.day, ["day", "日"])] as [(Part, [String])] where l.contains(where: { n.contains($0) }) { return p }
        return n.isEmpty || n.contains("am/pm") || n.contains("午") ? .half : nil
    }
    private static func words(_ e: AXUIElement) -> String { AX.str(e, kAXValueDescriptionAttribute) }
    /// Nil where nothing has been filled in yet. A half of the day is 0 or 1.
    private static func value(_ e: AXUIElement, _ p: Part) -> Int? {
        let n = (AX.attr(e, kAXValueAttribute) as? NSNumber)?.intValue ?? Int(AX.str(e, kAXValueAttribute))
        if p == .half { guard let n, n >= 0 else { return nil }; let w = words(e).lowercased(); return w.contains("pm") || w.contains("下午") ? 1 : w.contains("am") || w.contains("上午") ? 0 : n }
        guard let n else { return nil }
        return n == 0 && [.year, .month, .day].contains(p) ? nil : n
    }
    static func parts(_ e: AXUIElement) -> [(AXUIElement, Part)] {
        var q = AX.elems(e, kAXChildrenAttribute), i = 0, out: [(AXUIElement, Part)] = []
        while i < q.count, i < 40 {
            let x = q[i]; i += 1
            if AX.str(x, kAXRoleAttribute) == "AXIncrementor" { if let p = part(x) { out.append((x, p)) } } else { q += AX.elems(x, kAXChildrenAttribute) }
        }
        return Set(out.map(\.1)).count == out.count && out.count > 1 ? out : []
    }
    /// What stands in it, or nothing as long as a part is missing. An hour of 0 on a clock with two halves is an empty one.
    static func read(_ l: [(AXUIElement, Part)]) -> String {
        var v: [Part: Int] = [:]; for (e, p) in l { guard let x = value(e, p) else { return "" }; v[p] = x }
        if let h = v[.half] { guard let x = v[.hour], x > 0 else { return "" }; v[.hour] = x % 12 + h * 12 }
        // Midnight and an empty field look alike where there is nothing but hours and minutes, all of them 0.
        let d = v[.year].map { String(format: "%04d-%02d", $0, v[.month] ?? 1) + (v[.day].map { String(format: "-%02d", $0) } ?? "") }
        let t = v[.hour].map { String(format: "%02d:%02d", $0, v[.minute] ?? 0) + (v[.second].map { String(format: ":%02d", $0) } ?? "") }
        return [d, t].compactMap { $0 }.joined(separator: " ")
    }
    static func form(_ l: [(AXUIElement, Part)]) -> String { let p = Set(l.map(\.1)); return [p.contains(.year) ? (p.contains(.day) ? "2026-12-31" : "2026-12") : nil, p.contains(.hour) ? "19:30" : nil].compactMap { $0 }.joined(separator: " ") }
    /// "2026-12-26 19:30", "12月26日 下午7点半", "7:30 PM".
    static func parse(_ s: String, now: Date = Date()) -> [Part: Int] {
        func hit(_ r: String) -> [Int?]? {
            guard let x = try? NSRegularExpression(pattern: r, options: .caseInsensitive), let m = x.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).flatMap { Int(s[$0]) } }
        }
        var v: [Part: Int] = [:]
        if let d = hit(#"(\d{4})\s*[-/.年]\s*(\d{1,2})(?:\s*[-/.月]\s*(\d{1,2}))?"#) { v[.year] = d[0]; v[.month] = d[1]; v[.day] = d[2] }
        else if let d = hit(#"(\d{1,2})\s*[-/月]\s*(\d{1,2})"#) { v[.year] = Calendar.current.component(.year, from: now); v[.month] = d[0]; v[.day] = d[1] }
        if let t = hit(#"(\d{1,2})\s*[:：点时]\s*(\d{1,2})?(?:\s*[:：分]\s*(\d{1,2}))?"#) {
            var h = t[0] ?? 0; let l = s.lowercased()
            if l.contains("pm") || s.contains("下午") || s.contains("晚上") { h = h % 12 + 12 } else if l.contains("am") || s.contains("上午") || s.contains("凌晨") { h %= 12 }
            v[.hour] = h; v[.minute] = t[1] ?? (s.contains("半") ? 30 : 0); v[.second] = t[2] ?? 0
        }
        return v
    }
    /// Steps every part to where it belongs, as the small arrows beside it would. No keys, no focus, so it works behind other windows.
    static func fill(_ l: [(AXUIElement, Part)], _ s: String) -> Bool {
        var v = parse(s); let halves = l.contains { $0.1 == .half }
        guard l.allSatisfy({ $0.1 == .second || $0.1 == .half && v[.hour] != nil || v[$0.1] != nil }) else { return false }
        if halves, let h = v[.hour] { v[.half] = h / 12; v[.hour] = h % 12 == 0 ? 12 : h % 12 }
        func step(_ e: AXUIElement, _ up: Bool) { AXUIElementPerformAction(e, (up ? kAXIncrementAction : kAXDecrementAction) as CFString); usleep(1500) }
        // The day last: how far it goes depends on the month.
        for (e, p) in l.sorted(by: { a, _ in a.1 != .day }) {
            let want = v[p] ?? 0
            // An untouched part shows 0 as well. Touched once, it counts.
            step(e, true)
            for _ in 0..<140 {
                guard let now = value(e, p) else { step(e, true); continue }
                if now == want { break }
                step(e, p == .half || now < want)
            }
        }
        for _ in 0..<20 { if l.allSatisfy({ value($0.0, $0.1) == (v[$0.1] ?? 0) }) { return true }; usleep(10_000) }
        return false
    }
}
