import Foundation
import SwiftUI

/// What each task has used: requests, tokens and money. Everything that is paid for is in the hours; what belongs to a task is with the task
/// as well, so the difference is what listening took. Kept on this Mac for 30 days, with a few words of each task to tell them apart.
final class Ledger: ObservableObject, @unchecked Sendable {
    struct Sum: Codable, Equatable {
        /// `blind`: requests to a service whose prices are not known. `bare`: from before tokens were counted. `wait`: milliseconds to the first word, over `timed` requests.
        var n = 0, fresh = 0, cached = 0, out = 0, yuan = 0.0, blind = 0, bare = 0, wait = 0.0, timed = 0
        var tokens: Int { fresh + cached + out }
        /// How much of what was sent had been seen before, which costs a fraction.
        var hit: Double? { fresh + cached > 0 ? Double(cached) / Double(fresh + cached) : nil }
        static func + (a: Sum, b: Sum) -> Sum { Sum(n: a.n + b.n, fresh: a.fresh + b.fresh, cached: a.cached + b.cached, out: a.out + b.out, yuan: a.yuan + b.yuan, blind: a.blind + b.blind, bare: a.bare + b.bare, wait: a.wait + b.wait, timed: a.timed + b.timed) }
        static func - (a: Sum, b: Sum) -> Sum { Sum(n: max(0, a.n - b.n), fresh: max(0, a.fresh - b.fresh), cached: max(0, a.cached - b.cached), out: max(0, a.out - b.out), yuan: max(0, a.yuan - b.yuan), blind: max(0, a.blind - b.blind), bare: max(0, a.bare - b.bare), wait: max(0, a.wait - b.wait), timed: max(0, a.timed - b.timed)) }
    }
    enum End: String, Codable { case going, loose, aside, done, asked, stopped }
    struct Deed: Codable, Identifiable, Equatable { let id: Int; var name: String, at: Double, last: Double, spent = 0.0, end = End.going, sum = Sum(), model = "" }
    private struct Book: Codable { var hours: [String: [String: Sum]] = [:], deeds: [Deed] = [], next = 1 }

    static let shared = Ledger(Prefs.headless ? nil : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive/usage.json"))
    /// The task a request is made for. Whatever is started from within a task carries it along.
    @TaskLocal static var deed: Int?
    /// The time of day: `nowMs` only tells how long the Mac has been on.
    static var now: Double { Date().timeIntervalSince1970 * 1000 }
    private let l = NSLock(), file: URL?
    private var book = Book(), dirty = false, told = false
    init(_ f: URL?) { file = f; if let f, let d = try? Data(contentsOf: f), let b = try? JSONDecoder().decode(Book.self, from: d) { book = b } }

    // MARK: writing

    /// `on`: the last one was a question, or this carries it on, so it is still the same task. `again`: goes back to one that was put aside.
    func begin(_ goal: String, on: Bool = false, again: Int? = nil, at t: Double = Ledger.now) -> Int {
        change {
            if let again, let i = find(again) { book.deeds[i].end = .going; book.deeds[i].last = t; return again }
            if let i = book.deeds.indices.last {
                let d = book.deeds[i], open = d.end == .going || d.end == .loose
                // Begun on half a sentence and begun again on the whole of it.
                if open && t - d.last < 30_000 || on && t - d.last < 180_000 && d.end != .aside {
                    if open || !on { book.deeds[i].name = Self.brief(goal) }
                    if d.end == .going { book.deeds[i].spent += t - d.last }
                    book.deeds[i].end = .going; book.deeds[i].last = t; return d.id
                }
                if d.end == .loose || d.end == .going && d.sum.n == 0 { book.deeds.remove(at: i) } else if d.end == .going { book.deeds[i].end = .stopped }
            }
            let id = book.next; book.next += 1
            book.deeds.append(Deed(id: id, name: Self.brief(goal), at: t, last: t))
            let old = t - 30 * 86_400_000; book.deeds.removeAll { $0.at < old }; if book.deeds.count > 2000 { book.deeds.removeFirst(book.deeds.count - 2000) }
            return id
        }
    }
    func end(_ id: Int, _ how: End, _ goal: String? = nil, at t: Double = Ledger.now) {
        change {
            guard let i = find(id), book.deeds[i].end == .going || book.deeds[i].end == .loose else { return }
            if book.deeds[i].end == .going { book.deeds[i].spent += max(0, t - book.deeds[i].last) }
            book.deeds[i].last = t; book.deeds[i].end = how
            if let goal { book.deeds[i].name = Self.brief(goal) }
            // Called off before anything had been asked or done.
            if how == .stopped, book.deeds[i].sum.n == 0 { book.deeds.remove(at: i) }
        }
    }
    /// It was not meant for Dive after all. What it took counts as listening.
    func drop(_ id: Int) { change { book.deeds.removeAll { $0.id == id } } }
    func bill(_ s: Sum, _ model: String, for id: Int?, at t: Double = Ledger.now) {
        change {
            let h = Self.hour(t); book.hours[h, default: [:]][model, default: Sum()] = (book.hours[h]?[model] ?? Sum()) + s
            if book.hours.count > 24 * 31 { let old = Self.hour(t - 31 * 86_400_000); book.hours = book.hours.filter { $0.key >= old } }
            if let id, let i = find(id) { book.deeds[i].sum = book.deeds[i].sum + s; book.deeds[i].model = model }
        }
    }
    func clear() { change { book.deeds = [] } }
    private func find(_ id: Int) -> Int? { book.deeds.lastIndex { $0.id == id } }
    private func change<T>(_ f: () -> T) -> T {
        let (r, tell, save) = l.withLock { () -> (T, Bool, Bool) in let r = f(), t = !told, s = !dirty; told = true; dirty = true; return (r, t, s) }
        if tell { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in l.withLock { told = false }; objectWillChange.send() } }
        if save, file != nil { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { [self] in flush() } }
        return r
    }
    func flush() {
        guard let file, let d = l.withLock({ () -> Data? in guard dirty else { return nil }; dirty = false; return try? JSONEncoder().encode(book) }) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? d.write(to: file, options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    /// A few words, enough to know it by. Long numbers may be somebody's phone or card.
    static func brief(_ goal: String) -> String { goal.oneLine.replacingOccurrences(of: #"https?://\S+"#, with: "网页", options: .regularExpression).replacingOccurrences(of: #"\d{6,}"#, with: "•••", options: .regularExpression).clipped(40) }

    // MARK: what was there before

    /// The first time: out of the log of the last days, which holds every request, and the daily totals from before that.
    func recall(_ log: URL = Trace.shared.url, days: [String: [Double]] = [:]) {
        guard l.withLock({ book.hours.isEmpty }), let text = try? String(contentsOf: log, encoding: .utf8) else { return }
        var now: Int?, last: (Int, Double)?, aside: [Int] = []
        for line in text.split(separator: "\n") {
            guard ["\"bill\"", "\"turn\"", "\"done\"", "\"stop\"", "\"ignore\"", "\"switch\"", "\"back\""].contains(where: { line.contains($0) }), let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let k = o["k"] as? String, let t = (o["t"] as? NSNumber)?.doubleValue else { continue }
            func over(_ e: End) { if let n = now { end(n, e, at: t); last = (n, t); now = nil } }
            switch k {
            case "turn": if now == nil || last?.0 != now { now = begin(o["goal"] as? String ?? "", again: aside.isEmpty || last?.0 != -1 ? nil : aside.popLast(), at: t); last = nil }
            case "done": over(.done)
            case "stop": over(.stopped)
            case "switch": if let n = now { end(n, .aside, at: t); aside.append(n); now = nil }
            case "back": last = (-1, t)
            case "cmd" where o["line"] as? String == "ignore": if let n = now { drop(n); now = nil }
            case "bill":
                let m = o["model"] as? String ?? "", input = o["in"] as? Int ?? 0, hit = o["hit"] as? Int ?? -1, out = o["out"] as? Int ?? 0, h = hit < 0 ? input * 3 / 4 : hit
                let p = Models.all.first { $0.model == m } ?? (m.hasPrefix("deepseek-v4") ? .deepseek : nil), c = p.map { Meter.charge(input, h, out, $0, at: Date(timeIntervalSince1970: t / 1000)) } ?? nil
                // A request that was still under way when its task ended is written down a moment later.
                let id = o["why"] as? String == "command" ? now ?? last.flatMap { $0.0 > 0 && t - $0.1 < 10_000 ? $0.0 : nil } : nil
                bill(Sum(n: 1, fresh: input - h, cached: h, out: out, yuan: c ?? 0, blind: c == nil ? 1 : 0), m, for: id, at: t)
            default: break
            }
        }
        if let n = now { end(n, .stopped) }
        change {
            for (d, v) in days where v.count > 1 {
                let had = book.hours.filter { $0.key.hasPrefix(d) }.values.flatMap(\.values).reduce(Sum(), +), n = Int(v[0]) - had.n
                if n > 0 { book.hours[d + " 00", default: [:]]["早先的记录"] = Sum(n: n, yuan: max(0, v[1] - had.yuan), bare: n) }
            }
        }
    }

    // MARK: reading

    enum Span: String, CaseIterable { case today = "今天", week = "7 天", month = "30 天"; var days: Int { self == .today ? 1 : self == .week ? 7 : 30 } }
    struct Bar: Identifiable { let id: Int, name: String, sum: Sum }
    struct Digest { var all = Sum(), rest = Sum(), deeds: [Deed] = [], bars: [Bar] = [], models: [(name: String, sum: Sum)] = [] }
    func digest(_ s: Span, at now: Date = Date()) -> Digest {
        let b = l.withLock { book }, c = Calendar.current, from = c.date(byAdding: .day, value: 1 - s.days, to: c.startOfDay(for: now))!, first = Self.hour(from.timeIntervalSince1970 * 1000)
        var g = Digest(), m: [String: Sum] = [:], slot: [String: Sum] = [:]
        for (h, l) in b.hours where h >= first { for (k, v) in l { g.all = g.all + v; m[k] = (m[k] ?? Sum()) + v; let q = s == .today ? h : String(h.prefix(10)); slot[q] = (slot[q] ?? Sum()) + v } }
        g.models = m.map { ($0.key, $0.value) }.sorted { ($0.sum.yuan, $0.sum.n) > ($1.sum.yuan, $1.sum.n) }
        g.deeds = b.deeds.filter { $0.at >= from.timeIntervalSince1970 * 1000 && $0.end != .loose }.reversed()
        g.rest = g.all - g.deeds.reduce(Sum()) { $0 + $1.sum }
        g.bars = (0..<(s == .today ? 24 : s.days)).map { i in
            let d = c.date(byAdding: s == .today ? .hour : .day, value: i, to: from)!, k = Self.hour(d.timeIntervalSince1970 * 1000), q = c.dateComponents([.month, .day], from: d)
            return Bar(id: i, name: s == .today ? "\(i) 点" : "\(q.month!)/\(q.day!)", sum: slot[s == .today ? k : String(k.prefix(10))] ?? Sum())
        }
        return g
    }
    private static let clock = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH"; return f }()
    static func hour(_ t: Double) -> String { clock.string(from: Date(timeIntervalSince1970: t / 1000)) }

    // MARK: in words

    static func tokens(_ n: Int) -> String { n < 10_000 ? n.formatted() : n < 100_000_000 ? String(format: n < 1_000_000 && n % 10_000 >= 500 ? "%.1f 万" : "%.0f 万", Double(n) / 1e4) : String(format: "%.2f 亿", Double(n) / 1e8) }
    static func money(_ s: Sum) -> String {
        if s.n > 0, s.blind == s.n { return "没填价格" }
        return s.yuan == 0 ? "0 元" : s.yuan < 0.001 ? "<0.001 元" : String(format: s.yuan < 0.1 ? "%.3f 元" : "%.2f 元", s.yuan)
    }
    static func when(_ t: Double, now: Date = Date()) -> String {
        let d = Date(timeIntervalSince1970: t / 1000), c = Calendar.current, x = c.dateComponents([.month, .day, .hour, .minute], from: d), hm = String(format: "%d:%02d", x.hour!, x.minute!)
        return c.isDate(d, inSameDayAs: now) ? hm : c.isDate(d, inSameDayAs: now.addingTimeInterval(-86400)) ? "昨天 \(hm)" : "\(x.month!)/\(x.day!) \(hm)"
    }
    static func long(_ ms: Double) -> String { let s = max(1, Int((ms / 1000).rounded())); return s < 60 ? "\(s) 秒" : s < 3600 ? "\(s / 60) 分 \(s % 60) 秒" : "\(s / 3600) 小时 \(s % 3600 / 60) 分" }
}
