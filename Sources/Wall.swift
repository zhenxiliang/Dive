import Foundation

/// Nothing goes to the model unless it belongs to something the person asked for.
/// Every request passes here, so a slip anywhere else cannot make Dive send, or spend, on its own.
final class Wall: @unchecked Sendable {
    static let shared = Wall()
    /// `command`: part of a task. `weigh`: one sentence, words only, to tell whether it was meant for Dive. `trial`: a button in the settings.
    enum Why: String { case command, weigh, trial }
    private let l = NSLock()
    private var open = false, spokeAt = -1e12, closedAt = -1e12, asking = false, idle: [Double] = []
    private(set) var held = 0

    /// Open from the moment a command is taken until it is finished or stopped.
    func command(_ on: Bool, now: Double = nowMs()) { l.withLock { if open && !on { closedAt = now }; open = on; if on { idle = []; asking = false } } }
    /// Dive has put a question to the person: any short answer counts.
    func question() { l.withLock { asking = true; idle = [] } }
    /// Something was just said, and may be asked about for a few seconds.
    func heard() { l.withLock { spokeAt = nowMs() } }
    func lets(_ w: Why) -> Bool {
        l.withLock {
            let ok = w == .trial || w == .command && open || w == .weigh && (open || nowMs() - spokeAt < 8000)
            if !ok { held += 1 }
            return ok
        }
    }
    /// People talking to each other: after four sentences in a row that were not for Dive, stop asking about more of them until a minute of quiet, or a plain command.
    func chatting(now: Double = nowMs()) -> Bool {
        l.withLock {
            // Right after a task, "that's not right" and "the second one" are about it.
            guard !open, !asking, now - closedAt > 90_000 else { return false }
            guard idle.count >= 4, let last = idle.last, now - last < 60_000 else { if let last = idle.last, now - last >= 60_000 { idle = [] }; return false }
            idle.append(now); idle.removeFirst(idle.count - 4)
            return true
        }
    }
    func verdict(_ forDive: Bool, now: Double = nowMs()) { l.withLock { if forDive { idle = [] } else { idle.append(now); if idle.count > 4 { idle.removeFirst() } } } }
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
    static func add(input: Int, hit: Int, out: Int, by p: Profile = .deepseek) {
        let h = hit < 0 ? input * 3 / 4 : hit, k = day(Date())
        // Another service charges its own prices. When they are not known, that is said instead of guessing.
        let known = p.id == "deepseek" || p.inPrice != nil && p.outPrice != nil
        let c = p.id == "deepseek" ? cost(fresh: input - h, cached: h, out: out) : known ? (Double(input) * p.inPrice! + Double(out) * p.outPrice!) / 1e6 : 0
        l.withLock {
            load(); spent += c
            let was = tally[k] ?? [0, 0]; tally[k] = [was[0] + 1, was[1] + c, (was.count > 2 ? was[2] : 0) + (known ? 0 : 1)]
            if tally.count > 31 { for old in tally.keys.sorted().dropLast(31) { tally[old] = nil } }
            if !Prefs.headless { Prefs.d.set(tally, forKey: "meter") }
        }
    }
    private static func load() { if !loaded { loaded = true; if !Prefs.headless { tally = Prefs.d.dictionary(forKey: "meter") as? [String: [Double]] ?? [:] } } }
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
