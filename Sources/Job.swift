import Foundation

/// A task Dive carries through on its own: what to do, what is done, what was learned. Survives a stop or a crash.
struct Job: Codable {
    var goal: String
    var steps: [String] = []
    var ticked: Set<Int> = []
    var notes: [String] = []
    /// What the screen really said when each note was made, taken by the app and not by the model.
    var proofs: [String: String]?
    /// Things only the person can approve, left for the end.
    var waiting: [String] = []
    var at = Date()

    var left: [Int] { steps.indices.map { $0 + 1 }.filter { !ticked.contains($0) } }
    var board: String {
        var s = "[计划] " + steps.enumerated().map { "\(ticked.contains($0.offset + 1) ? "✓" : "☐")\($0.offset + 1) \($0.element)" }.joined(separator: "；")
        if !notes.isEmpty { s += "\n[记录]\n" + notes.map { n in "- " + n + (proofs?[n].map { "〔当时画面：\($0)〕" } ?? "") }.joined(separator: "\n") }
        if !waiting.isEmpty { s += "\n[等用户确认] " + waiting.joined(separator: "；") }
        return s
    }
    private static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive/" + (Prefs.headless ? "job-test.json" : "job.json"))
    }
    func save() {
        guard let d = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        FileManager.default.createFile(atPath: Self.url.path, contents: d, attributes: [.posixPermissions: 0o600])
    }
    static func load() -> Job? {
        guard let d = try? Data(contentsOf: url), let j = try? JSONDecoder().decode(Job.self, from: d), Date().timeIntervalSince(j.at) < 3 * 86400 else { return nil }
        return j
    }
    static func clear() { try? FileManager.default.removeItem(at: url) }
    /// "Why did you stop?" is about the task that was going on, not a new one.
    static func isNudge(_ s: String) -> Bool {
        let f = s.folded
        return f.count <= 40 && ["怎么没有继续", "怎么没继续", "怎么不继续", "为什么不", "为什么没", "怎么停", "怎么没有进行", "没有继续", "没做完", "还没好", "怎么不动", "接着刚才", "继续呀", "继续啊"].contains { f.contains($0) }
    }
    static func wantsResume(_ s: String) -> Bool {
        let f = s.folded
        return f.count <= 14 && ["继续刚才", "继续之前", "继续上次", "接着刚才", "接着上次", "继续做", "接着做", "继续任务"].contains { f.contains($0) } || ["继续", "接着来"].contains(f)
    }
}
