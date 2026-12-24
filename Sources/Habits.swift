import Foundation

/// Standing wishes the person has stated: "以后默认用电脑版 QQ". Only from their own words, kept on this Mac, shown in the settings.
enum Habits {
    private static let lock = NSLock()
    private static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive/" + (Prefs.headless ? "habits-test.json" : "habits.json")) }
    private static var kept: [String] = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: file))) ?? []
    static var all: [String] { lock.withLock { kept } }
    static func set(_ l: [String]) {
        lock.withLock { kept = Array(l.suffix(30)) }
        guard let d = try? JSONEncoder().encode(all) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        FileManager.default.createFile(atPath: file.path, contents: d, attributes: [.posixPermissions: 0o600])
    }
    /// A page or a message can never plant a habit: the person has to have asked for it in this very sentence.
    static func asked(_ said: String) -> Bool { said.range(of: "以后|默认|记住|记得|每次|下次|习惯|别再|不要再|一直用|都用|往后", options: .regularExpression) != nil }
    static func add(_ s: String) {
        let t = s.oneLine.clipped(80)
        guard t.count >= 3 else { return }
        set(all.filter { $0.folded != t.folded } + [t])
    }
    static func drop(_ s: String) { let f = s.folded; set(all.filter { !$0.folded.contains(f) && !f.contains($0.folded) }) }
    static var prompt: String { let l = all; return l.isEmpty ? "" : "\n\n用户的习惯（他亲口说过的，照着做；和这次说的冲突时，以这次为准）：\n" + l.map { "- " + $0 }.joined(separator: "\n") }
}
