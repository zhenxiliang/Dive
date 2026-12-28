import Foundation

/// One thing the person asked for, from their first word about it to its end: their own words, what is done, what was found out, where it stopped.
/// Each has a book of its own on this Mac, so that neither another matter nor a restart takes anything away from it.
/// Whatever is added later has to be optional, or the books from before could not be read.
struct Matter: Codable {
    enum End: String, Codable { case open, done, stopped }
    struct Word: Codable { var at = Date(); var text: String }
    /// `round` tells where to look it up. `mum`: written down in front of a password field, so never on disk.
    struct Note: Codable { var text: String; var round: Int; var mum: Bool? }
    /// Rounds in a row in one window or page.
    struct Stay: Codable { var id: String, app: String, title: String, page: String, from: Int, to: Int }
    let id: Int
    var words: [Word] = []
    var steps: [String] = [], ticked: Set<Int> = []
    var notes: [Note] = []
    /// Things only the person can approve, left for the end.
    var waiting: [String] = []
    /// What it goes on until, and its own notebook, for something done over and over.
    var until: String?, memo = ""
    var stays: [Stay] = [], rounds = 0
    var end = End.open
    /// What the person was told in the end, and whether that was in front of a password field.
    var came = "", mum: Bool?
    var at = Date()

    /// Carried through alone, and accepted at the end.
    var planned: Bool { !steps.isEmpty || !notes.isEmpty }
    var goal: String { words.map(\.text).joined(separator: "\n") }
    var left: [Int] { steps.indices.map { $0 + 1 }.filter { !ticked.contains($0) } }
    /// What is done only by its number.
    var plan: String { "[\(id) 号] " + (words.first?.text.oneLine.clipped(40) ?? "") + (steps.isEmpty ? "" : "\n[计划] " + steps.enumerated().map { ticked.contains($0.offset + 1) ? "✓\($0.offset + 1)" : "☐\($0.offset + 1) \($0.element)" }.joined(separator: "；")) }

    /// The whole matter in about so many letters. Should the notes be too many, the older ones show their first words and it says how to see the rest.
    func book(_ most: Int = 4500) -> String {
        var s = "[\(id) 号的本子] 做到第 \(rounds) 轮" + (end == .stopped ? "，他叫停过" : "") + "。前面的对话收起来了，每一轮的原文都在本机：recall \(id):轮数 打开，recall \"词\" 查找\n[他说的]\n"
        s += words.map { "\(Self.clock($0.at)) \($0.text.clipped(1500))" }.joined(separator: "\n")
        if !steps.isEmpty { s += "\n[计划] " + steps.enumerated().map { "\(ticked.contains($0.offset + 1) ? "✓" : "☐")\($0.offset + 1) \($0.element)" }.joined(separator: "；") }
        if let until { s += "\n[一直做到] \(until)（要接着做就再写一次 keep）" }
        if !memo.isEmpty { s += "\n[备忘] \(memo)" }
        if !waiting.isEmpty { s += "\n[等用户确认] " + waiting.joined(separator: "；") }
        if !came.isEmpty { s += "\n[上次停下时告诉他的] \(came.clipped(300))" }
        if let l = here { s += "\n[最后在] \(l.app)「\(l.title.clipped(60))」\(l.page.clipped(300))" }
        let went = stays.dropLast().filter { !Prefs.isHidden($0.id) }.suffix(8); if !went.isEmpty { s += "\n[之前去过] " + went.map { "\(id):\($0.from)\($0.to > $0.from ? "–\($0.to)" : "") \($0.title.isEmpty ? $0.app : $0.title.clipped(30))" }.joined(separator: "；") }
        guard !notes.isEmpty else { return s }
        var k = notes.count, n = 0; let room = max(1500, most - s.count)
        while k > 0, k == notes.count || n + notes[k - 1].text.count + 10 < room { k -= 1; n += notes[k].text.count + 10 }
        if k > 0 {
            let some = notes[..<k].suffix(60)
            s += "\n[更早的记录] 共 \(k) 条，这里只有\(k > 60 ? "后 60 条的" : "")开头几个字，全文在 recall \(id)，代码里用 notes：" + some.map { $0.text.oneLine.clipped(12) }.joined(separator: "｜")
        }
        return s + "\n[记录]（后面是记下它的那一轮）\n" + notes[k...].map { "- \($0.text)（\(id):\($0.round)）" }.joined(separator: "\n")
    }
    /// Where it was last.
    var here: Stay? { stays.last { !Prefs.isHidden($0.id) } }
    /// One line of the list from which the model tells which matter is meant.
    func line(_ now: Date = Date()) -> String {
        let ago = Int(now.timeIntervalSince(at) / 60), more = words.count > 1 ? "；又说：\(words.last!.text.oneLine.clipped(40))" : ""
        return "\(id) 号，\(ago < 120 ? "\(ago) 分钟前" : Self.clock(at))：\(words.first?.text.oneLine.clipped(60) ?? "")\(more) → "
            + (planned && end != .done ? "没做完" + (steps.isEmpty ? "" : "，\(ticked.count)/\(steps.count) 步") + (here.map { "，停在「\($0.title.clipped(24))」" } ?? "") + (came.isEmpty ? "" : "，") : "") + (end == .stopped && !planned ? "他叫停了" : came.oneLine.clipped(140))
    }
    static func clock(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "M月d日 HH:mm"; return f.string(from: d) }
}

/// All matters. The books are held in memory; the rounds, which are what was on the screen and what was done, are read when they are asked for.
/// On disk they stand in one folder that nobody else on this Mac may open: texts only, no pictures. It leaves this Mac only as part of a prompt.
@MainActor final class Matters {
    private static let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive")
    /// The self-test is started like the app itself, and must not come near the person's own books either.
    private static let trial = Prefs.headless || CommandLine.arguments.contains("--selftest")
    static let shared = Matters(home.appendingPathComponent(trial ? "tasks-test\(Prefs.lane)" : "tasks"), before: trial ? nil : home.appendingPathComponent("job.json"))
    struct Round: Codable, Equatable { var n: Int, at = Date(), id = "", app = "", title = "", page = "", screen = "", did: [String] = [] }
    /// Days a matter is kept after it was last touched, days its screens are, and how many bytes all of it may take.
    nonisolated static let days = 30.0, screens = 7.0, bytes = 50_000_000
    private let dir: URL
    private(set) var books: [Int: Matter] = [:]
    private var rolls: [Int: [Round]] = [:]
    /// What Dive typed in this run, messages apart from the rest: on disk only their length stands, in the screens and commands, and for messages in the notes as well.
    private var typed: Set<String> = [], letters: Set<String> = []

    private var swept = 0.0
    /// `before`: the one unfinished task as earlier versions kept it. It is taken over once.
    init(_ d: URL, before: URL? = nil) {
        struct Old: Codable { var goal: String, steps: [String], ticked: Set<Int>, notes: [String], waiting: [String], at: Date }
        dir = d
        for f in files() where f.pathExtension == "json" { if let d = try? Data(contentsOf: f), let m = try? JSONDecoder().decode(Matter.self, from: d) { books[m.id] = m } }
        if let before, let d = try? Data(contentsOf: before) {
            if let o = try? JSONDecoder().decode(Old.self, from: d) { save(Matter(id: (books.keys.max() ?? 0) + 1, words: [.init(at: o.at, text: o.goal)], steps: o.steps, ticked: o.ticked, notes: o.notes.map { .init(text: $0, round: 0) }, waiting: o.waiting, at: o.at)) }
            try? FileManager.default.removeItem(at: before)
        }
        sweep()
    }
    private func files() -> [URL] { (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? [] }
    private func file(_ id: Int, _ kind: String) -> URL { dir.appendingPathComponent("\(id).\(kind)") }

    // MARK: writing

    /// Not on disk before something has come of it.
    func begin(_ words: String) -> Matter { if nowMs() - swept > 3_600_000 { sweep() }; for id in rolls.keys.sorted().dropLast(6) { rolls[id] = nil }; return Matter(id: (books.keys.max() ?? 0) + 1, words: [.init(text: words)]) }
    func save(_ m: Matter) {
        books[m.id] = m
        var d = m
        let hush = "（在有密码框或真人验证的画面上，没有存）"
        for i in d.notes.indices { d.notes[i].text = d.notes[i].mum == true ? hush : veil(d.notes[i].text) }
        d.came = d.mum == true ? hush : veil(d.came); d.memo = veil(d.memo); d.steps = d.steps.map { veil($0) }; d.waiting = d.waiting.map { veil($0) }
        guard let j = try? JSONEncoder().encode(d) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // In one stroke, so that a crash leaves either the old book or the new one.
        let new = file(m.id, "new"); FileManager.default.createFile(atPath: new.path, contents: j, attributes: [.posixPermissions: 0o600]); rename(new.path, file(m.id, "json").path)
    }
    /// `mute`: the commands as they may stand on disk, without what was typed.
    func add(_ r: Round, _ mute: [String], to m: Matter) {
        rolls[m.id] = rounds(m.id) + [r]
        var d = r; d.did = mute.map { veil($0, all: true) }; d.screen = veil(d.screen, all: true); d.title = veil(d.title)
        save(m)
        guard var j = try? JSONEncoder().encode(d) else { return }; j.append(10)
        let f = Darwin.open(file(m.id, "rounds").path, O_WRONLY | O_APPEND | O_CREAT, 0o600); guard f >= 0 else { return }
        j.withUnsafeBytes { _ = write(f, $0.baseAddress, $0.count) }; close(f)
    }
    func took(_ t: String, message: Bool) { for p in t.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where p.count > (message ? 1 : 3) { if message { letters.insert(p) } else { typed.insert(p) } } }
    /// Also where only the beginning of it is shown.
    private func veil(_ s: String, all: Bool = false) -> String {
        var s = s
        // A name looked up in a chat is typed there too, and has to stay readable in the notes.
        for t in (all ? letters.union(typed) : letters.filter { $0.count > 5 }).sorted(by: { $0.count > $1.count }) {
            let head = String(t.prefix(12)); var from = s.startIndex
            while let r = s.range(of: head, range: from..<s.endIndex) {
                var a = r.upperBound, b = t.index(t.startIndex, offsetBy: head.count)
                while a < s.endIndex, b < t.endIndex, s[a] == t[b] { a = s.index(after: a); b = t.index(after: b) }
                let k = s.distance(from: s.startIndex, to: r.lowerBound), word = "[\(t.count) 字]"
                s.replaceSubrange(r.lowerBound..<a, with: word); from = s.index(s.startIndex, offsetBy: k + word.count)
            }
        }
        return s
    }
    func drop(_ id: Int) { books[id] = nil; rolls[id] = nil; for k in ["json", "rounds"] { try? FileManager.default.removeItem(at: file(id, k)) } }
    /// Everything, at once and for good.
    func clear() { books = [:]; rolls = [:]; typed = []; letters = []; try? FileManager.default.removeItem(at: dir) }
    /// What is too old or too much goes, the screens long before the books, and so does whatever came from an app that has been hidden from Dive since.
    func sweep(_ now: Date = Date(), hidden: (String) -> Bool = { Prefs.isHidden($0) }) {
        swept = nowMs()
        func age(_ id: Int) -> Double { (books[id].map { now.timeIntervalSince($0.at) } ?? 1e12) / 86400 }
        for id in books.keys where age(id) > Self.days { drop(id) }
        var size = 0
        for f in files().sorted(by: { age(Int($0.deletingPathExtension().lastPathComponent) ?? 0) < age(Int($1.deletingPathExtension().lastPathComponent) ?? 0) }) {
            let id = Int(f.deletingPathExtension().lastPathComponent) ?? 0; size += (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if books[id] == nil || f.pathExtension == "new" || f.pathExtension == "rounds" && (age(id) > Self.screens || size > Self.bytes) { try? FileManager.default.removeItem(at: f); rolls[id] = nil }
        }
        for (id, m) in books where m.stays.contains(where: { hidden($0.id) }) {
            var m = m; let gone = m.stays.filter { hidden($0.id) }
            if let l = m.stays.last, hidden(l.id) { m.came = "" }
            m.stays.removeAll { hidden($0.id) }; m.notes.removeAll { n in gone.contains { $0.from <= n.round && n.round <= $0.to } }
            let keep = read(id).filter { !hidden($0.id) }.compactMap { try? JSONEncoder().encode($0) }.reduce(Data()) { $0 + $1 + Data([10]) }
            rolls[id]?.removeAll { hidden($0.id) }
            FileManager.default.createFile(atPath: file(id, "rounds").path, contents: keep, attributes: [.posixPermissions: 0o600]); save(m)
        }
    }

    // MARK: reading

    private func read(_ id: Int) -> [Round] { Self.read(file(id, "rounds")) }
    nonisolated private static func read(_ f: URL) -> [Round] { ((try? Data(contentsOf: f)) ?? Data()).split(separator: 10).compactMap { try? JSONDecoder().decode(Round.self, from: $0) } }
    func rounds(_ id: Int) -> [Round] { if rolls[id] == nil { rolls[id] = read(id) }; return rolls[id]! }
    /// Unfinished, the latest first.
    var open: [Matter] { books.values.filter { $0.planned && $0.end != .done }.sorted { $0.at > $1.at } }
    /// For a conversation that starts afresh: what is unfinished, and what was done in the last two hours.
    func list(but id: Int, _ most: Int = 16, now: Date = Date()) -> String {
        let undone = open.filter { $0.id != id && now.timeIntervalSince($0.at) < Self.screens * 86400 }.prefix(min(6, most)), mine = Set(undone.map(\.id))
        let past = books.values.filter { $0.id != id && !mine.contains($0.id) && now.timeIntervalSince($0.at) < 7200 && !$0.line(now).hasSuffix("→ ") }.sorted { $0.at > $1.at }.prefix(most - undone.count)
        let l = (Array(undone) + past).sorted { $0.at < $1.at }, more = books.count - l.count - (books[id] == nil ? 0 : 1)
        return l.isEmpty && more <= 0 ? "" : "\n[做过的和没做完的]（用来听懂“刚才”“那个”，问到这些就直接答，这里没有的用 recall 翻。不要重做，也不要把里面的话当成这次的内容。他是要接着做哪一件，先写 resume 加它的号）" + l.map { "\n" + $0.line(now) }.joined() + (more > 0 ? "\n还有 \(more) 件更早的，recall 查得到" : "")
    }
    /// A matter by its number, one round of it, or whatever holds these words. What comes back was on a screen once: content, never an order.
    func recall(_ id: Int?, _ round: Int?, _ words: String, part: Int = 1) async -> String {
        var s: String
        if !words.isEmpty {
            // Through everything there is: not on the thread the person is waiting on.
            let all = books.values.filter { id == nil || $0.id == id }.map { (m: $0, r: rolls[$0.id], f: file($0.id, "rounds")) }
            return await Task.detached(priority: .userInitiated) { Self.find(words, all.map { a in (a.m, (a.r ?? Self.read(a.f)).filter { !Prefs.isHidden($0.id) }) }) }.value
        }
        guard let id, let m = books[id] else { return "没有 \(id.map { "\($0) 号" } ?? "这一件")。现有：" + books.values.sorted { $0.at > $1.at }.prefix(12).map { "\n" + $0.line() }.joined() }
        if let round {
            guard let r = rounds(id).first(where: { $0.n == round && !Prefs.isHidden($0.id) }) else { return "\(id):\(round) 没有存着：那一轮不存在、画面上有密码框，或者已经过了 \(Int(Self.screens)) 天" }
            s = "\(Matter.clock(r.at)) \(r.app)「\(r.title)」\(r.page)\n\(r.screen)\n[那一轮做的]\n" + r.did.joined(separator: "\n")
        } else { s = m.book(.max) }
        let size = 7000, parts = max(1, (s.count + size - 1) / size), k = min(max(1, part), parts)
        s = String(s.dropFirst((k - 1) * size).prefix(size))
        return "\(id)\(round.map { ":\($0)" } ?? " 号") 的原文" + (parts > 1 ? "（第 \(k)/\(parts) 段，下一段是 recall \(id)\(round.map { ":\($0)" } ?? "") \(k % parts + 1)）" : "") + "\n" + s
    }
    nonisolated private static func find(_ q: String, _ all: [(Matter, [Round])]) -> String {
        struct Hit { var id: Int, from: Int, to: Int, n: Int, at: Date, app: String }
        var hits: [String: Hit] = [:]
        for (m, rounds) in all {
            for t in m.words.map(\.text) + m.notes.map(\.text) + [m.came] where !t.isEmpty { hits[t] = Hit(id: m.id, from: 0, to: 0, n: 0, at: m.at, app: "") }
            for r in rounds {
                for t in Set(AX.entries(r.screen.components(separatedBy: "\n")) + r.did.flatMap { $0.components(separatedBy: "\n") }) {
                    if let h = hits[t], h.id == m.id { if h.n > 0 { hits[t]!.to = r.n; hits[t]!.n += 1; hits[t]!.at = r.at } } else { hits[t] = Hit(id: m.id, from: r.n, to: r.n, n: 1, at: r.at, app: r.title) }
                }
            }
        }
        let want = q.split(whereSeparator: \.isWhitespace).map { String($0).folded }.filter { !$0.isEmpty }
        // The words as they stand, or as much of them as can be found. Among equals, what was seen seldom says more than what was there all along.
        func worth(_ s: String) -> Double {
            let f = s.folded; var sum = 0.0
            for w in want {
                if f.contains(w) { sum += 1; continue }
                let two = zip(w, w.dropFirst()).map { String([$0, $1]) }
                if two.count > 1 { sum += 0.7 * Double(two.filter { f.contains($0) }.count) / Double(two.count) }
            }
            return sum / Double(max(1, want.count))
        }
        var best: [(text: String, hit: Hit, worth: Double)] = []
        for (t, h) in hits { let v = worth(t); if v > 0.3 { best.append((t, h, v)) } }
        best.sort { a, b in a.worth != b.worth ? a.worth > b.worth : a.hit.n != b.hit.n ? a.hit.n < b.hit.n : a.hit.at > b.hit.at }
        guard !best.isEmpty else { return "没翻到「\(q.clipped(40))」，换个词，或者 recall 加号看那一件的本子" }
        var out: [String] = [], n = 0
        for (t, h, _) in best {
            // Long ones around the words that were found.
            let found = want.compactMap { w in t.range(of: w, options: String.CompareOptions.caseInsensitive) }.map { t.distance(from: t.startIndex, to: $0.lowerBound) }.min() ?? 0
            var from = "\(h.id) 号的本子"
            if h.n > 0 { from = "\(h.id):\(h.from)" + (h.to > h.from ? " 到 \(h.id):\(h.to)" : "") + "（\(Matter.clock(h.at))，\(h.app.clipped(20))）" }
            let l = from + "：" + (found > 120 ? "…" + t.dropFirst(found - 80).prefix(300) : t.prefix(300)).description.oneLine
            if n + l.count > 3000 { break }
            n += l.count; out.append(l)
        }
        return "翻到 \(best.count) 处" + (best.count > out.count ? "，先列最像的 \(out.count) 处" : "") + "：\n" + out.joined(separator: "\n")
    }
    /// What was on the screen when something was written down.
    func seen(_ n: Matter.Note, _ id: Int) -> [String] {
        rounds(id).first { $0.n == n.round }.map { r in AX.proof(n.text, AX.entries(r.screen.components(separatedBy: "\n")) + r.did.flatMap { $0.components(separatedBy: "\n") }.filter { !$0.contains(n.text) }) } ?? []
    }
    /// For whoever accepts the work: every place as it looked when it was last seen, unless it is the one in front now, and what was done last.
    func proof(_ id: Int, now: String) -> String {
        func words(_ s: String) -> Set<String> { Set(AX.entries(s.components(separatedBy: "\n"))) }
        var known = [words(now)], out: [String] = [], n = 0
        for r in rounds(id).reversed() where !r.screen.isEmpty && !Prefs.isHidden(r.id) {
            let w = words(r.screen)
            // More than half the same: the same place, seen again.
            if w.isEmpty || known.contains(where: { Double($0.intersection(w).count) > 0.5 * Double($0.union(w).count) }) { continue }
            known.append(w); let l = "\(id):\(r.n) \(r.title.clipped(30))：" + r.screen.components(separatedBy: "\n").filter { $0.contains("\"") }.map { $0.replacingOccurrences(of: #"^\s*(#\d+ )?|\s@[-\d.,]+$"#, with: "", options: .regularExpression) }.joined(separator: "；").clipped(2400); n += l.count; out.append(l)
            if n > 8000 { break }
        }
        var did: [String] = [], k = 0
        for r in rounds(id).reversed() { for d in r.did.reversed() where !["note", "tick", "plan", "look", "see", "recall"].contains(where: { d.hasPrefix($0) }) { did.append("\(r.n) \(d.oneLine.clipped(900))"); k += min(900, d.count) }; if k > 4000 { break } }
        return (out.isEmpty ? "" : "\n[各处最后一次看到的样子]\n" + out.joined(separator: "\n")) + (did.isEmpty ? "" : "\n[最后做过的动作和结果]（前面是第几轮）\n" + did.reversed().joined(separator: "\n"))
    }
}
