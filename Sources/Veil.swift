import AppKit
import ApplicationServices
import Vision

/// Some apps keep whole pages loaded behind the one they show, a sign-in form among them, and accessibility reports them all alike.
/// A page counts only if its words can be found in the very picture that is about to be looked at.
enum Veil {
    struct Page { let e: AXUIElement; let frame: CGRect; var secure = false; var words: [(s: String, at: CGRect)] = [] }
    private struct Known { let e: AXUIElement; let pid: pid_t; let look: Reflex.Small?; let at: Double }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [Known] = []

    nonisolated(unsafe) private static var fine: [pid_t: (at: Double, pages: Int, secure: Bool)] = [:]
    /// Reading the picture takes a moment. A window found to show all its pages is not read again until its pages change, or a while has passed.
    static func settled(_ s: Snapshot) -> Bool { lock.withLock { fine[s.pid].map { nowMs() - $0.at < 20_000 && $0.pages == s.pages.count && $0.secure == s.hasSecure } ?? false } }
    static func settle(_ s: Snapshot) { lock.withLock { fine[s.pid] = (nowMs(), s.pages.count, s.hasSecure) } }

    /// Pages lately found not to be on the screen.
    static func hidden(_ pid: pid_t) -> [AXUIElement] { lock.withLock { known.filter { $0.pid == pid && nowMs() - $0.at < 20_000 }.map(\.e) } }
    /// What was found holds only while the window goes on looking much the same.
    static func stale(_ pid: pid_t, _ look: Reflex.Small?) -> Bool {
        lock.withLock {
            guard let k = known.first(where: { $0.pid == pid }) else { return false }
            guard let a = k.look, let b = look, !changed(a, b) else { known.removeAll { $0.pid == pid }; return true }
            return false
        }
    }
    static func keep(_ l: [AXUIElement], _ pid: pid_t, _ look: Reflex.Small?) { lock.withLock { known.removeAll { $0.pid == pid || nowMs() - $0.at > 60_000 }; known += l.map { Known(e: $0, pid: pid, look: look, at: nowMs()) } } }
    /// A page coming to the front repaints a good part of the window.
    private static func changed(_ a: Reflex.Small, _ b: Reflex.Small) -> Bool {
        guard a.w == b.w, a.h == b.h else { return true }
        var n = 0, all = 0
        for y in stride(from: 1, to: a.h, by: 5) { for x in stride(from: 1, to: a.w, by: 5) {
            let i = (y * a.w + x) * 3; all += 1
            if (0..<3).reduce(0, { $0 + abs(Int(a.px[i + $1]) - Int(b.px[i + $1])) }) > 60 { n += 1 }
        } }
        return n * 100 > all * 3
    }

    /// Pages none of whose words are in the picture. Empty when that cannot be told, as with a picture that is blank.
    static func missing(_ s: Snapshot, _ shot: Shot) -> [AXUIElement] {
        let size = max(1, s.frame.width * s.frame.height)
        let big = s.pages.filter { ($0.secure || $0.frame.width * $0.frame.height > size * 0.1) && $0.words.count >= 3 }
        guard big.count > 1 || big.contains(where: \.secure) && s.pages.count > 1 else { return [] }
        let area = big.flatMap(\.words).reduce(CGRect.null) { $0.union($1.at) }.insetBy(dx: -12, dy: -12).intersection(shot.crop)
        guard area.width > 20, area.height > 20, let read = words(shot, area) else { return [] }
        let share = big.map { p -> Double in
            let n = p.words.filter { w in read.contains { r in r.at.insetBy(dx: -24, dy: -14).intersects(w.at) && (r.s.contains(w.s) || r.s.count >= 2 && w.s.contains(r.s)) } }.count
            return Double(n) / Double(p.words.count)
        }
        // Either another page is found where it says it is, or the place is full of words and not one of them is from this page.
        let other = share.contains { $0 >= 0.5 }
        let out = zip(big, share).filter { p, n in
            guard n < 0.2 else { return false }
            return other || p.words.count >= 5 && read.filter { p.frame.intersects($0.at) }.count >= 6 && !p.words.contains { w in read.contains { $0.s.contains(w.s) } }
        }.map(\.0.e)
        Trace.shared.log("veil", ["words": big.map(\.words.count), "seen": share.map { Int($0 * 100) }, "read": read.count, "gone": out.count])
        return out
    }
    private static func words(_ shot: Shot, _ area: CGRect) -> [(s: String, at: CGRect)]? {
        let k = shot.size.width / max(1, shot.crop.width), v = shot.size.height / max(1, shot.crop.height)
        let r = CGRect(x: (area.minX - shot.crop.minX) * k, y: (area.minY - shot.crop.minY) * v, width: area.width * k, height: area.height * v)
        guard let src = CGImageSourceCreateWithData(shot.jpeg as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil)?.cropping(to: r) else { return nil }
        let o = VNRecognizeTextRequest(); o.recognitionLevel = .accurate; o.usesLanguageCorrection = false; o.recognitionLanguages = ["zh-Hans", "en-US"]
        guard (try? VNImageRequestHandler(cgImage: img).perform([o])) != nil else { return nil }
        return (o.results ?? []).compactMap { b in
            guard let t = b.topCandidates(1).first?.string.folded, !t.isEmpty else { return nil }
            let q = b.boundingBox
            return (t, CGRect(x: area.minX + q.minX * area.width, y: area.minY + (1 - q.maxY) * area.height, width: q.width * area.width, height: q.height * area.height))
        }
    }
}
