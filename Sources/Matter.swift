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
    struct Round: Codable, Equatable { var n: Int, at = Date(), id = "", app = "", title = "", page = "", screen = "", did: [String] = []
        /// What stands only in the picture, a row each, read by this Mac. Nil when it was not read.
        var drawn: [String]?
        /// On disk only: `screen` and `drawn` say merely where they differ from that earlier round.
        var like: Int?
        /// Everything there was, one thing to a line, and which lines stand together: the title with what the picture says, the list of controls, each command with what came of it.
        var lines: (all: [String], parts: [Range<Int>], drawn: Range<Int>) {
            var all = title.isEmpty ? [] : [title], parts: [Range<Int>] = []; let from = all.count
            all += drawn ?? []; let pic = from..<all.count, list = AX.entries(screen.components(separatedBy: "\n"))
            if !pic.isEmpty { parts.append(0..<all.count) }; parts.append((pic.isEmpty ? 0 : all.count)..<(all.count + list.count)); all += list
            for d in did { let l = d.components(separatedBy: "\n"); parts.append(all.count..<(all.count + l.count)); all += l }
            return (all, parts, pic)
        }
    }
    /// Days a matter is kept after it was last touched, days its screens are, and how many bytes all of it may take.
    nonisolated static let days = 30.0, screens = 7.0, bytes = 50_000_000
    private let dir: URL
    private(set) var books: [Int: Matter] = [:]
    private var rolls: [Int: [Round]] = [:]
    /// What Dive typed in this run, messages apart from the rest: on disk only their length stands, in the screens and commands, and for messages in the notes as well.
    private var typed: Set<String> = [], letters: Set<String> = []
    /// Rounds whose picture is still being read, the last of them, and how often everything was wiped. For each matter the round last written out in full.
    private var pending = 0, tail: Task<Void, Never>?, wiped = 0, full: [Int: Round] = [:]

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
    /// `mute`: the commands as they may stand on disk, without what was typed. The round is there at once; it goes to disk as soon as its picture has been read as well, for which nobody waits.
    func add(_ r: Round, _ mute: [String], to m: Matter, picture: Task<Print.Page?, Never>? = nil) {
        rolls[m.id] = rounds(m.id) + [r]
        save(m)
        guard picture != nil || pending > 0 else { write(r, mute, nil, m.id); return }
        pending += 1; let before = tail, era = wiped, id = m.id
        tail = Task {
            await before?.value
            let p = await picture?.value, secrets = Array(letters.union(typed))
            let rows = p.map { p in Task.detached(priority: .utility) { Print.lines(Print.veil(p.rows, secrets), p.width) } }, mild = await rows?.value
            pending -= 1
            // Meanwhile everything may have been wiped, the matter dropped, or the app hidden from Dive.
            guard era == wiped, books[id] != nil, !Prefs.isHidden(r.id) else { return }
            var r = r; if p?.hush == true { r = Round(n: r.n, at: r.at, id: r.id, app: r.app) } else { r.drawn = p.map { Print.lines($0.rows, $0.width) } }
            if let i = rolls[id]?.lastIndex(where: { $0.n == r.n }) { rolls[id]![i] = r }
            write(r, p?.hush == true ? [] : mute, p?.hush == true ? nil : mild, id)
        }
    }
    private func write(_ r: Round, _ mute: [String], _ drawn: [String]?, _ id: Int) {
        var d = r; d.did = mute.map { veil($0, all: true) }; d.screen = veil(d.screen, all: true); d.title = veil(d.title); d.drawn = drawn
        guard var j = try? JSONEncoder().encode(pack(d, id)) else { return }; j.append(10)
        let f = Darwin.open(file(id, "rounds").path, O_WRONLY | O_APPEND | O_CREAT, 0o600); guard f >= 0 else { return }
        j.withUnsafeBytes { _ = Darwin.write(f, $0.baseAddress, $0.count) }; close(f)
    }
    /// The same place is seen round after round. What stood there before is written as its lines in the round last written out in full, as long as that saves half.
    private func pack(_ r: Round, _ id: Int) -> Round {
        if let b = full[id], b.id == r.id {
            var d = r; d.like = b.n; d.screen = Self.pack(r.screen.components(separatedBy: "\n"), b.screen.components(separatedBy: "\n")).joined(separator: "\n"); d.drawn = r.drawn.map { Self.pack($0, b.drawn ?? []) }
            func size(_ r: Round) -> Int { r.screen.utf8.count + (r.drawn ?? []).reduce(0) { $0 + $1.utf8.count } }
            if size(d) * 2 < size(r) { return d }
        }
        full[id] = r; return r
    }
    /// "=12+5" stands for five lines from the twelfth on; a line that begins that way itself gets another "=".
    nonisolated static func pack(_ l: [String], _ base: [String]) -> [String] {
        var at: [String: Int] = [:], out: [String] = [], run = (from: 0, n: 0); for (i, x) in base.enumerated().reversed() { at[x] = i }
        func close() { if run.n > 0 { out.append("=\(run.from)+\(run.n)") }; run.n = 0 }
        for x in l {
            if run.n > 0, run.from + run.n < base.count, base[run.from + run.n] == x { run.n += 1; continue }
            close(); if let i = at[x], x.utf8.count > 8 { run = (i, 1) } else { out.append(x.hasPrefix("=") ? "=" + x : x) }
        }
        close(); return out
    }
    nonisolated static func unpack(_ l: [String], _ base: [String]) -> [String] {
        l.flatMap { x -> [String] in
            guard x.hasPrefix("=") else { return [x] }; if x.hasPrefix("==") { return [String(x.dropFirst())] }
            let n = x.dropFirst().split(separator: "+").compactMap { Int($0) }; return n.count == 2 ? Array(base.dropFirst(n[0]).prefix(n[1])) : []
        }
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
    func drop(_ id: Int) { books[id] = nil; rolls[id] = nil; full[id] = nil; for k in ["json", "rounds"] { try? FileManager.default.removeItem(at: file(id, k)) } }
    /// Everything, at once and for good.
    func clear() { wiped += 1; Print.forget(); books = [:]; rolls = [:]; full = [:]; typed = []; letters = []; try? FileManager.default.removeItem(at: dir) }
    /// What is too old or too much goes, the screens long before the books, and so does whatever came from an app that has been hidden from Dive since.
    func sweep(_ now: Date = Date(), hidden: (String) -> Bool = { Prefs.isHidden($0) }) {
        swept = nowMs()
        func age(_ id: Int) -> Double { (books[id].map { now.timeIntervalSince($0.at) } ?? 1e12) / 86400 }
        for id in books.keys where age(id) > Self.days { drop(id) }
        var size = 0
        for f in files().sorted(by: { age(Int($0.deletingPathExtension().lastPathComponent) ?? 0) < age(Int($1.deletingPathExtension().lastPathComponent) ?? 0) }) {
            let id = Int(f.deletingPathExtension().lastPathComponent) ?? 0; size += (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if books[id] == nil || f.pathExtension == "new" || f.pathExtension == "rounds" && (age(id) > Self.screens || size > Self.bytes) { try? FileManager.default.removeItem(at: f); rolls[id] = nil; full[id] = nil }
        }
        for (id, m) in books where m.stays.contains(where: { hidden($0.id) }) {
            var m = m; let gone = m.stays.filter { hidden($0.id) }
            if let l = m.stays.last, hidden(l.id) { m.came = "" }
            m.stays.removeAll { hidden($0.id) }; m.notes.removeAll { n in gone.contains { $0.from <= n.round && n.round <= $0.to } }
            full[id] = nil
            let keep = read(id).filter { !hidden($0.id) }.compactMap { try? JSONEncoder().encode(pack($0, id)) }.reduce(Data()) { $0 + $1 + Data([10]) }
            rolls[id]?.removeAll { hidden($0.id) }
            FileManager.default.createFile(atPath: file(id, "rounds").path, contents: keep, attributes: [.posixPermissions: 0o600]); save(m)
        }
    }

    // MARK: reading

    private func read(_ id: Int) -> [Round] { Self.read(file(id, "rounds")) }
    nonisolated private static func read(_ f: URL) -> [Round] {
        var whole: [Int: Round] = [:]
        return ((try? Data(contentsOf: f)) ?? Data()).split(separator: 10).compactMap {
            guard var r = try? JSONDecoder().decode(Round.self, from: $0) else { return nil }
            guard let k = r.like else { whole[r.n] = r; return r }
            let b = whole[k]; r.like = nil; r.screen = unpack(r.screen.components(separatedBy: "\n"), b?.screen.components(separatedBy: "\n") ?? []).joined(separator: "\n"); r.drawn = r.drawn.map { unpack($0, b?.drawn ?? []) }; return r
        }
    }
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
        // What was on the screen a moment ago may still be being read.
        let t = nowMs(); while pending > 0, nowMs() - t < 1500 { try? await Task.sleep(for: .milliseconds(15)) }
        if !words.isEmpty {
            // Through everything there is: not on the thread the person is waiting on.
            let all = books.values.filter { id == nil || $0.id == id }.map { (m: $0, r: rolls[$0.id], f: file($0.id, "rounds")) }
            return await Task.detached(priority: .userInitiated) { Self.find(words, all.map { a in (a.m, (a.r ?? Self.read(a.f)).filter { !Prefs.isHidden($0.id) }) }) }.value
        }
        guard let id, let m = books[id] else { return "没有 \(id.map { "\($0) 号" } ?? "这一件")。现有：" + books.values.sorted { $0.at > $1.at }.prefix(12).map { "\n" + $0.line() }.joined() }
        if let round {
            guard let r = rounds(id).first(where: { $0.n == round && !$0.screen.isEmpty && !Prefs.isHidden($0.id) }) else { return "\(id):\(round) 没有存着：那一轮不存在、画面上有密码框，或者已经过了 \(Int(Self.screens)) 天" }
            s = "\(Matter.clock(r.at)) \(r.app)「\(r.title)」\(r.page)\n\(r.screen)\n" + (r.drawn?.isEmpty == false ? "[图上的字]（\(Self.told)上面的控件里没有这些字）\n" + r.drawn!.joined(separator: "\n") + "\n" : "") + "[那一轮做的]\n" + r.did.joined(separator: "\n")
        } else { s = m.book(.max) }
        let size = 7000, parts = max(1, (s.count + size - 1) / size), k = min(max(1, part), parts)
        s = String(s.dropFirst((k - 1) * size).prefix(size))
        return "\(id)\(round.map { ":\($0)" } ?? " 号") 的原文" + (parts > 1 ? "（第 \(k)/\(parts) 段，下一段是 recall \(id)\(round.map { ":\($0)" } ?? "") \(k % parts + 1)）" : "") + "\n" + s
    }
    nonisolated private static let told = "本机从画面上认的。后面带 (?) 的那个数、那个字没有认准：告诉他时要照实说没看准，或者把原来那一处再打开看清楚；没带的照常说。@ 是离左边多远，0–1000，上下对得齐的是同一列。"
    nonisolated private static func find(_ q: String, _ all: [(Matter, [Round])]) -> String {
        struct Hit { var id: Int, from: Int, to: Int, n: Int, at: Date, worth = 0.0, about = 0, seen: Round? = nil, line = 0 }
        // One script for both sides: what is read off a picture may come out in the other one.
        func same(_ s: String) -> String { s.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? s }
        let want = same(q).split(whereSeparator: \.isWhitespace).map { String($0).folded }.filter { !$0.isEmpty }, twos = want.map { w in zip(w, w.dropFirst()).prefix(62).map { String([$0, $1]) } }
        // Of each word: the whole of it, or which pairs of its letters.
        var known: [String: [UInt64]] = [:]
        func found(_ s: String) -> [UInt64] {
            if let k = known[s] { return k }
            let f = s.folded, k = want.indices.map { i in f.contains(want[i]) ? UInt64.max : twos[i].count < 2 ? 0 : twos[i].enumerated().reduce(UInt64(0)) { f.contains($1.element) ? $0 | 1 << UInt64($1.offset) : $0 } }
            known[s] = k; return k
        }
        func worth(_ k: [UInt64]) -> Double { zip(k, twos).reduce(0) { $0 + ($1.0 == .max ? 1 : 0.7 * Double($1.0.nonzeroBitCount) / Double(max(1, $1.1.count))) } / Double(max(1, want.count)) }
        // Most rounds have nothing to do with it. That shows in their text as it stands, without taking it apart line by line.
        let bits = zip(want, twos).map { w, two in (two.isEmpty ? [w] : two).map { p in Set([p, p.uppercased(), p.capitalized, p.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? p]).map { Array($0.utf8) } } }
        func touches(_ r: Round) -> Bool {
            var text = ([r.title, r.screen] + (r.drawn ?? []) + r.did).joined(separator: "\n")
            let share = text.withUTF8 { t in bits.reduce(0) { sum, w in sum + Double(w.count { $0.contains { memmem(t.baseAddress!, t.count, $0, $0.count) != nil } }) / Double(w.count) } }
            return share > 0.2 * Double(want.count)
        }
        var hits: [String: Hit] = [:]
        for (m, rounds) in all {
            for (t, n) in m.words.map({ ($0.text, 0) }) + m.notes.map({ ($0.text, $0.round) }) + [(m.came, 0)] where !t.isEmpty { let v = worth(found(same(t))); if v > 0.3 { hits[t] = Hit(id: m.id, from: n, to: n, n: 0, at: m.at, worth: v) } }
            for r in rounds where touches(r) {
                let l = r.lines.all, one = same(l.joined(separator: "\n")).components(separatedBy: "\n"), k = (one.count == l.count ? one : l).map(found)
                // A line counts for what it says itself and for what stands around it: the name is often in the heading, and the figure asked about further down.
                let whole = worth(k.reduce(want.map { _ in 0 }) { zip($0, $1).map { $0 | $1 } }); if whole <= 0.3 { continue }
                let about = k.count { worth($0) > 0.3 }
                for (i, t) in l.enumerated() {
                    let own = worth(k[i]), v = (own + whole) / 2; if own == 0 || v <= 0.3 { continue }
                    let key = plain(t).folded
                    guard var h = hits[key], h.id == m.id else { hits[key] = Hit(id: m.id, from: r.n, to: r.n, n: 1, at: r.at, worth: v, about: about, seen: r, line: i); continue }
                    if h.n == 0 || h.to == r.n { continue }
                    // Shown where most is said about it, and of those the last time.
                    h.to = r.n; h.n += 1; h.at = r.at; if (v, about) >= (h.worth, h.about) { h.worth = v; h.about = about; h.seen = r; h.line = i }; hits[key] = h
                }
            }
        }
        // Among equals, what was seen seldom says more than what was there all along.
        let best = hits.sorted { a, b in let (x, y) = (a.value, b.value); return x.worth != y.worth ? x.worth > y.worth : x.n != y.n ? x.n < y.n : x.at != y.at ? x.at > y.at : x.line < y.line }
        guard !best.isEmpty else { return "没翻到「\(q.clipped(40))」，换个词，或者 recall 加号看那一件的本子" }
        var out: [String] = [], n = 0, left = best.count, shown: [(text: String, two: Set<String>, figures: [String])] = [], drawn = false
        for (key, h) in best {
            if out.count > 2, h.worth < 0.7 * best[0].value.worth { break }
            var from = "\(h.id) 号的本子" + (h.from > 0 ? "（\(h.id):\(h.from) 记下的）" : ""), body = key, room = out.count < 3 ? 600 : 300
            if let r = h.seen {
                let (l, parts, pic) = r.lines, t = plain(l[h.line]), f = t.folded, two = Print.pairs(f), nums = AX.figures(t)
                // The same line read a little differently, or already there beside one that was found.
                if shown.contains(where: { $0.text.contains(f) || $0.figures == nums && Double($0.two.intersection(two).count) > 0.8 * Double($0.two.union(two).count) }) { left -= 1; continue }
                var part = parts.first { $0.contains(h.line) } ?? h.line..<(h.line + 1); if h.line > 0, part.lowerBound == 0, !r.title.isEmpty { part = 1..<part.upperBound }
                let at = around(l, part, pic, h.line, room); for i in at { let t = plain(l[i]); shown.append((t.folded, Print.pairs(t.folded), AX.figures(t))) }
                let inPic = at.contains { pic.contains($0) }; drawn = drawn || inPic
                from = "\(h.id):\(r.n)（\(Matter.clock(r.at))，\(r.title.clipped(20))\(inPic ? "，图上的字" : r.drawn?.isEmpty == false ? "，那一屏另有图上的字" : "")\(h.n > 1 ? "，\(h.id):\(h.from) 到 \(h.id):\(h.to) 见过 \(h.n) 次" : "")）"
                // How far from the left matters only where several stand side by side.
                body = at.map { pic.contains($0) && !l[$0].contains("｜") ? plain(l[$0]) : l[$0] }.joined(separator: at.count > 1 ? "；" : ""); room = max(room, at.count > 1 ? body.count : 0)
            }
            // Long ones around the words that were found.
            let found = want.compactMap { w in body.range(of: w, options: String.CompareOptions.caseInsensitive) }.map { body.distance(from: body.startIndex, to: $0.lowerBound) }.min() ?? 0
            let l = from + "：" + (body.count > room && found > 120 ? "…" + body.dropFirst(found - 80).prefix(room) : body.prefix(room)).description.oneLine
            if n + l.count > 3000 { break }
            n += l.count; out.append(l)
        }
        return "翻到 \(left) 处" + (left > out.count ? "，先列最像的 \(out.count) 处" : "") + (drawn ? "（图上的字：\(told)）" : "") + "：\n" + out.joined(separator: "\n")
    }
    /// A line without the places of its pieces. What may have been misread stays marked: most answers are given from here.
    nonisolated private static func plain(_ s: String) -> String { s.contains(" @") ? s.replacingOccurrences(of: #" @\d+(?=｜|$)"#, with: "", options: .regularExpression) : s }
    /// A line and what stands next to it, as far as there is room: a name says little without the figure below it. Of a table also the row it begins with.
    nonisolated private static func around(_ l: [String], _ part: Range<Int>, _ pic: Range<Int>, _ i: Int, _ room: Int) -> [Int] {
        var take: Set = [i], n = l[i].count, a = i, b = i, more = true
        func add(_ k: Int) -> Bool { guard part.contains(k), !take.contains(k) else { return take.contains(k) }; guard n + l[k].count <= room else { return false }; take.insert(k); n += l[k].count; return true }
        if pic.contains(i), l[i].contains("｜") { var top = i; while pic.contains(top - 1), l[top - 1].contains("｜") { top -= 1 }; _ = add(top) }
        while more, n < room / 2 { more = false; if add(b + 1) { b += 1; more = true }; if n < room / 2, add(a - 1) { a -= 1; more = true } }
        return take.sorted()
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
