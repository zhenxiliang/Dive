import Foundation

/// Nothing goes to the model unless it belongs to something the person asked for.
/// Every request passes here, so a slip anywhere else cannot make Dive send, or spend, on its own.
final class Wall: @unchecked Sendable {
    static let shared = Wall()
    /// `command`: part of a task. `weigh`: one sentence, words only, to tell whether it was meant for Dive. `trial`: a button in the settings.
    enum Why: String { case command, weigh, trial }
    private let l = NSLock()
    private var open = false, spokeAt = -1e12, closedAt = -1e12, asking = false, purse = 6.0, filledAt = 0.0
    private(set) var held = 0

    /// Open from the moment a command is taken until it is finished or stopped.
    /// What has just been begun was not meant for Dive after all: no reason to listen more closely than before.
    private var vain = false
    func dismissed() { l.withLock { vain = true } }
    func command(_ on: Bool, now: Double = nowMs()) { l.withLock { if open && !on { if !vain { closedAt = now }; vain = false }; open = on; if on { asking = false } } }
    /// Dive has put a question to the person: any short answer counts.
    func question() { l.withLock { asking = true } }
    /// Something was just said, and may be asked about for a few seconds.
    func heard() { l.withLock { spokeAt = nowMs() } }
    func lets(_ w: Why) -> Bool {
        l.withLock {
            let ok = w == .trial || w == .command && open || w == .weigh && (open || nowMs() - spokeAt < 8000)
            if !ok { held += 1 }
            return ok
        }
    }
    /// How long the next question of this kind has to wait, in milliseconds. A few in a row go at once; talk without end gets one every eight
    /// seconds, for all that was said in between. So nothing is passed over, and what it can cost has a ceiling.
    func ration(now: Double = nowMs()) -> Double {
        l.withLock {
            // Right after a task, "that's not right" and "the second one" are about it.
            guard !open, !asking, now - closedAt > 90_000 else { return 0 }
            purse = min(6, purse + (now - filledAt) / 8000); filledAt = now
            if purse >= 1 { purse -= 1; return 0 }
            return (1 - purse) * 8000
        }
    }
}

/// What was used, counted on this Mac from the figures DeepSeek sends back.
enum Meter {
    private static let l = NSLock()
    nonisolated(unsafe) private static var spent = 0.0, tally: [String: [Double]] = [:], loaded = false
    /// Dollars for a million tokens: new input, cached input, output. Twice that at DeepSeek's busy hours.
    static let price = (fresh: 0.15, cached: 0.003, out: 0.6), yuan = 7.1
    static func busyHour(_ d: Date) -> Bool {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let x = c.dateComponents([.hour, .weekday], from: d), h = x.hour ?? 0
        return (2...6).contains(x.weekday ?? 0) && ((1..<4).contains(h) || (6..<10).contains(h))
    }
    static func cost(fresh: Int, cached: Int, out: Int, at d: Date = Date()) -> Double {
        (Double(fresh) * price.fresh + Double(cached) * price.cached + Double(out) * price.out) / 1e6 * yuan * (busyHour(d) ? 2 : 1)
    }
    private static func day(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d) }
    /// Another service charges its own prices. When they are not known, that is said instead of guessing.
    static func charge(_ input: Int, _ hit: Int, _ out: Int, _ p: Profile, at d: Date = Date()) -> Double? {
        if p.genuine { return cost(fresh: input - hit, cached: hit, out: out, at: d) }
        guard let a = p.inPrice, let b = p.outPrice else { return nil }
        return (Double(input) * a + Double(out) * b) / 1e6
    }
    static func add(input: Int, hit: Int, out: Int, by p: Profile = .deepseek, wait: Double = 0) {
        let h = hit < 0 ? input * 3 / 4 : hit, k = day(Date()), paid = charge(input, h, out, p), known = paid != nil, c = paid ?? 0
        Ledger.shared.bill(.init(n: 1, fresh: input - h, cached: h, out: out, yuan: c, blind: known ? 0 : 1, wait: wait, timed: wait > 0 ? 1 : 0), p.model, for: Ledger.deed)
        l.withLock {
            load(); spent += c
            let was = tally[k] ?? [0, 0]; tally[k] = [was[0] + 1, was[1] + c, (was.count > 2 ? was[2] : 0) + (known ? 0 : 1)]
            if tally.count > 31 { for old in tally.keys.sorted().dropLast(31) { tally[old] = nil } }
            if !Prefs.headless { Prefs.d.set(tally, forKey: "meter") }
        }
    }
    private static func load() { if !loaded { loaded = true; if !Prefs.headless { tally = Prefs.d.dictionary(forKey: "meter") as? [String: [Double]] ?? [:] } } }
    /// Requests and yuan for each of the last days.
    static var days: [String: [Double]] { l.withLock { load(); return tally } }
    /// Requests and yuan, today and over the last 30 days.
    static var today: (n: Int, yuan: Double) { l.withLock { load(); let t = tally[day(Date())] ?? [0, 0]; return (Int(t[0]), t[1]) } }
    static var month: (n: Int, yuan: Double) { l.withLock { load(); return (Int(tally.values.map { $0[0] }.reduce(0, +)), tally.values.map { $0[1] }.reduce(0, +)) } }
    /// Requests over the last 30 days to a service whose prices are not known.
    static var unpriced: Int { l.withLock { load(); return Int(tally.values.map { $0.count > 2 ? $0[2] : 0 }.reduce(0, +)) } }
    /// Since the task in hand began.
    static var task: Double { get { l.withLock { spent } } set { l.withLock { spent = newValue } } }
    static func say(_ y: Double) -> String { y < 0.005 ? "不到 0.01 元" : "约 " + show(y) }
    static func show(_ y: Double) -> String { y < 0.005 ? "不到 0.01 元" : String(format: "%.2f 元", y) }
}
