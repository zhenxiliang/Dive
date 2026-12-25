import Foundation
import NaturalLanguage

/// Words worth getting right: what the person entered, what they keep using, and corrections. Kept on this Mac only.
/// Things are learned only from sentences meant for Dive, and only in a spelling that is known to be right:
/// typed by the person, or written by the model after it had worked out what was meant.
enum Hotwords {
    struct Store: Codable {
        struct Seen: Codable { var n: Int; var at: Date }
        var seen: [String: Seen] = [:]
        /// Heard so, meant so. Applied before anything else looks at the sentence.
        var fixes: [String: String] = [:]
        /// How often a guess has proved right; twice makes it a correction.
        var guesses: [String: Int] = [:]
        /// Removed by the person; never learned again.
        var barred: Set<String> = []
        /// The person's own: names and rare words, each with what was heard instead of it. Absent in older files.
        var mine: [String: Own]?
    }
    struct Own: Codable, Equatable { var heard: [String] = []; var at = Date() }
    private static let lock = NSLock()
    private static var kept: Store = {
        guard let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Store.self, from: d) else { return Store() }
        return s
    }()
    private static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive/" + (Prefs.headless ? "words-test.json" : "words.json")) }
    static var store: Store { lock.withLock { kept } }
    private static func edit(_ f: (inout Store) -> Void) {
        let s: Store = lock.withLock { f(&kept); return kept }
        guard let d = try? JSONEncoder().encode(s) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        FileManager.default.createFile(atPath: file.path, contents: d, attributes: [.posixPermissions: 0o600])
    }

    /// Used three times makes a word a regular.
    static let often = 3
    static var learned: [String] {
        let l = store.seen.filter { $0.value.n >= often }
        // "基础" and "模型" that only ever came up as "基础模型" are not words of their own.
        return l.filter { w in !l.contains { $0.key.count > w.key.count && $0.key.contains(w.key) && Double($0.value.n) >= Double(w.value.n) * 0.8 } }.sorted { ($0.value.n, $0.key) > ($1.value.n, $1.key) }.map(\.key)
    }
    /// The person's own words, the latest first.
    static var own: [(word: String, heard: [String])] { (store.mine ?? [:]).sorted { ($0.value.at, $0.key) > ($1.value.at, $1.key) }.map { ($0.key, $0.value.heard) } }
    /// Added by hand: one word or a whole list of them.
    @discardableResult static func add(_ l: [String]) -> Int {
        let new = l.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { (2...24).contains($0.count) }
        guard !new.isEmpty else { return 0 }
        edit { k in var m = k.mine ?? [:]; for w in new { if m[w] == nil { m[w] = .init() }; k.barred.remove(w) }; k.mine = m }
        return new.count
    }
    static func remove(_ w: String) {
        edit { k in k.mine?[w] = nil; k.seen[w] = nil; k.barred.insert(w); k.fixes = k.fixes.filter { $0.value != w }; k.guesses = k.guesses.filter { !$0.key.hasSuffix("→" + w) } }
        if Prefs.words.contains(w) { Prefs.words.removeAll { $0 == w } }
    }
    /// A word that turned out to be another one. The model says which; it only counts when the person really said it, or something that sounds like it.
    static func learn(_ w: String, heard: String?, said: String) -> Bool {
        let w = w.trimmingCharacters(in: .whitespacesAndNewlines), s = said.lowercased()
        guard (2...16).contains(w.count), !w.contains(where: { "，。！？,.!?\n".contains($0) }), !store.barred.contains(w) else { return false }
        let h = heard.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { (2...16).contains($0.count) && $0.lowercased() != w.lowercased() && s.contains($0.lowercased()) ? $0 : nil }
        guard s.contains(w.lowercased()) || h != nil || !Hearing.near(said, [w]).isEmpty else { return false }
        edit { k in var m = k.mine ?? [:], o = m[w] ?? .init(); o.at = Date(); if let h, !o.heard.contains(h) { o.heard = [h] + o.heard.prefix(5) }; m[w] = o; k.mine = m }
        // Twice the same slip, and it is put right before anyone sees it. Only between words that sound alike: "茶壶" may still be said.
        if let h, !Hearing.near(h, [w]).isEmpty { proved(h, w) }
        return true
    }
    /// What the talk has been about these last minutes; it is likely to come up again.
    private nonisolated(unsafe) static var late: [(w: String, at: Double)] = []
    static func lately(_ s: String) { let l = terms(s).filter { (2...6).contains($0.count) }.prefix(6); lock.withLock { late = Array((l.map { ($0, nowMs()) } + late.filter { x in !l.contains(x.w) }).prefix(16)) } }
    static var recent: [String] { lock.withLock { late.filter { nowMs() - $0.at < 180_000 }.map(\.w) } }
    /// Everything dictation is checked against, the person's own words first.
    static var all: [String] { var out = own.map(\.word); for w in Prefs.words where !out.contains(w) { out.append(w) }; for w in learned.prefix(120) where !out.contains(w) { out.append(w) }; return out }

    static func fix(_ s: String) -> String {
        let f = store.fixes
        guard !f.isEmpty else { return s }
        return f.sorted { $0.key.count > $1.key.count }.reduce(s) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
    }
    static func setFixes(_ l: [String: String]) { edit { $0.fixes = l } }
    /// The list as the person left it: whatever they took out is gone for good.
    static func keep(_ l: [String]) {
        edit { s in
            for w in s.seen.filter({ $0.value.n >= often }).keys where !l.contains(w) { s.seen[w] = nil; s.barred.insert(w) }
            for w in l where s.seen[w] == nil { s.seen[w] = .init(n: often, at: Date()); s.barred.remove(w) }
        }
    }
    static func reset() { edit { $0 = Store() } }

    /// Everyday words that hold a sentence together. What stands between them is what the sentence is about.
    private static let glue: Set<String> = Set("我 你 他 她 它 们 我们 你们 他们 的 地 得 了 着 过 是 有 没 没有 不 要 不要 想 会 能 可以 在 把 被 给 帮 找 跟 和 与 或 到 去 来 从 用 对 让 向 为 就 都 也 还 再 又 很 太 最 更 只 先 后 然后 接着 现在 今天 明天 昨天 上周 下周 上 下 里 外 中 前 这 那 这个 那个 哪个 哪些 这些 那些 一 一个 一下 一些 几 几个 个 条 张 篇 份 款 次 第 第一 第二 看 看看 说 讲 问 发 写 画 做 弄 搞 点 点击 打开 关闭 关掉 启动 搜索 搜 查 查询 学习 导出 导入 输入 选择 选 添加 新建 创建 删除 保存 复制 粘贴 下载 上传 整理 总结 翻译 调研 分析 告诉 回复 提醒 播放 暂停 继续 开始 完成 结束 需要 应该 什么 怎么 怎样 为什么 多少 吗 呢 吧 啊 呀 哦 嗯 请 谢谢 东西 时候 内容 结果 问题 地方 方法 部分 情况 事情 时间 大家 自己 数字 上面 下面 里面 旁边 左边 右边 全部 所有 其他 另外 最后 消息 文件 页面 网页 窗口 按钮".split(separator: " ").map(String.init))
    /// Names of people and things, in Chinese or Latin letters, longest first.
    static func terms(_ s: String) -> [String] {
        guard s.count <= 200 else { return [] }
        var out: [String] = []
        for t in s.split(whereSeparator: { !($0.isASCII && $0.isLetter) }).map(String.init) where t.count >= 3 && t.count <= 18 { out.append(t) }
        let han = String(s.map { $0.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) } ? $0 : " " })
        let k = NLTokenizer(unit: .word); k.setLanguage(.simplifiedChinese); k.string = han
        var run: [String] = [], end = han.startIndex
        func flush() {
            for i in run.indices { var w = ""; for j in i..<run.count { w += run[j]; if w.count > 6 { break }; if w.count >= 2 { out.append(w) } } }
            run = []
        }
        for r in k.tokens(for: han.startIndex..<han.endIndex) { let w = String(han[r]); if glue.contains(w) { flush() } else { if r.lowerBound != end { flush() }; run.append(w) }; end = r.upperBound }
        flush()
        return out.sorted { $0.count > $1.count }
    }
    /// Counted once per task, however often it comes up in it.
    static func see(_ s: String, once: inout Set<String>) {
        let new = terms(s).filter { !once.contains($0) }
        guard !new.isEmpty else { return }
        new.forEach { once.insert($0) }
        edit { k in
            for w in new where !k.barred.contains(w) { k.seen[w] = .init(n: (k.seen[w]?.n ?? 0) + 1, at: Date()) }
            guard k.seen.count > 900 else { return }
            // Make room: what has not come up for two months goes, then the rarest.
            k.seen = k.seen.filter { $0.value.at.timeIntervalSinceNow > -60 * 86400 }
            for w in k.seen.sorted(by: { ($0.value.n, $0.value.at) < ($1.value.n, $1.value.at) }).prefix(max(0, k.seen.count - 700)) { k.seen[w.key] = nil }
        }
    }
    /// The model went with a guess about a misheard word. The second time, it becomes a correction.
    static func proved(_ heard: String, _ meant: String) {
        guard heard.count >= 2, heard.folded != meant.folded, !store.barred.contains(heard) else { return }
        edit { k in
            let key = heard + "→" + meant, n = (k.guesses[key] ?? 0) + 1
            k.guesses[key] = n
            if n >= 2, k.fixes[heard] == nil { k.fixes[heard] = meant; k.guesses[key] = nil }
            if k.guesses.count > 200 { k.guesses = k.guesses.filter { $0.value > 1 } }
        }
    }
}
