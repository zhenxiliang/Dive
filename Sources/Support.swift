import AppKit
import Security

@inline(__always) func nowMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

extension String {
    /// Shortened in the middle when the end carries figures: the plays, price or length of an entry usually come last.
    func ends(_ n: Int) -> String {
        guard count > n, suffix(14).contains(where: \.isNumber) else { return clipped(n) }
        return prefix(max(8, n - 22)) + "…" + suffix(21)
    }
    func clipped(_ n: Int) -> String { count <= n ? self : String(prefix(n)) + "…" }
    var oneLine: String {
        replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespaces)
    }
    /// Comparison form: no spaces, punctuation or case.
    var folded: String {
        lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
}

/// The key is held by the Keeper helper, whose fingerprint never changes, so updating Dive never triggers a keychain prompt.
enum KeyStore {
    private static let lock = NSLock()
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.dive.agent", kSecAttrAccount as String: "deepseek"]

    /// Asks only whether there is a key. Never prompts. Which services have one is written down apart from the keys; before that, the item could only be DeepSeek's.
    static func present(_ id: String = "deepseek") -> Bool {
        if Prefs.headless, let k = made(id) { return !k.isEmpty }
        if let l = Prefs.keyed { return l.contains(id) }
        return id == "deepseek" && SecItemCopyMatching(base as CFDictionary, nil) == errSecSuccess
    }

    private static func keeper(_ op: String, _ input: Data? = nil) -> (Int32, Data) {
        let p = Process(), out = Pipe(), inp = Pipe()
        p.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/DiveKeeper")
        p.arguments = [op]; p.standardOutput = out; p.standardInput = inp
        do { try p.run() } catch { return (-1, Data()) }
        if let input { inp.fileHandleForWriting.write(input) }
        try? inp.fileHandleForWriting.close()
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, d)
    }
    /// What went wrong last, for the person to read. Empty when all is well.
    static var trouble: String { note.withLock { said } }
    // A lock of its own: the other one may be held for as long as a keychain prompt stays open.
    private static let note = NSLock()
    private static var said = ""
    private static var vault = Vault(ask: { keeper($0, $1) })
    private static func use<T>(_ f: (inout Vault) -> T) -> T { lock.withLock { let r = f(&vault), t = vault.trouble; note.withLock { said = t }; return r } }
    /// May wait for a keychain prompt the first time; never call on the main thread.
    static func load(_ id: String) -> String? { if Prefs.headless, let k = made(id) { return k.isEmpty ? nil : k }; return use { $0.table()?[id] } }
    /// Keys made up by the hidden test copy, which can neither change nor remove one of the person's. An empty one stands for a removed one.
    nonisolated(unsafe) private static var makeBelieve: [String: String] = [:]
    static func made(_ id: String) -> String? { note.withLock { makeBelieve[id] } }
    @discardableResult static func save(_ key: String, for id: String) -> Bool {
        if Prefs.headless { note.withLock { makeBelieve[id] = key }; return true }
        return use { let ok = $0.save(key, for: id); if ok { Prefs.keyed = $0.known }; return ok }
    }
    /// False when the key may still be there.
    @discardableResult static func clear(_ id: String) -> Bool {
        if Prefs.headless { note.withLock { makeBelieve[id] = "" }; return true }
        return use { let ok = $0.clear(id); if ok { Prefs.keyed = $0.known }; return ok }
    }
}
/// One keychain item holds every key as JSON; an older item is a bare DeepSeek key. Because they share an item, nothing may be written
/// or removed unless what is there has been read first: "could not read" is not "there is none".
struct Vault {
    /// "load", "save" with the new content, or "clear". Answers 0 when done; loading answers 2 when there is no item.
    let ask: (String, Data?) -> (Int32, Data)
    private var cached: [String: String]?
    private(set) var trouble = ""
    var known: [String] { (cached ?? [:]).keys.sorted() }
    init(ask: @escaping (String, Data?) -> (Int32, Data)) { self.ask = ask }

    /// Nil when it could not be read.
    mutating func table() -> [String: String]? {
        if let cached { trouble = ""; return cached }
        let (r, d) = ask("load", nil)
        if r == 2 { trouble = ""; cached = [:]; return cached }
        guard r == 0, let s = String(data: d, encoding: .utf8) else { trouble = "钥匙串没读出来，可能锁着，或者刚才在弹窗里点了拒绝"; return nil }
        if let t = try? JSONDecoder().decode([String: String].self, from: d) { cached = t }
        else if s.isEmpty { cached = [:] }
        // A key never looks like this: it is the shared item, damaged. Taking it for a key would throw the others away.
        else if s.hasPrefix("{") { trouble = "钥匙串里的内容读不懂"; return nil }
        else { cached = ["deepseek": s] }
        trouble = ""
        return cached
    }
    mutating func save(_ key: String, for id: String) -> Bool {
        guard var t = table() else { trouble += "。为了不冲掉已经存着的密钥，这次没有保存。解锁后再试一次"; return false }
        t[id] = key
        return write(t)
    }
    mutating func clear(_ id: String) -> Bool {
        guard var t = table() else { trouble += "，所以没有删除。解锁后再试一次"; return false }
        guard t[id] != nil else { return true }
        t[id] = nil
        guard t.isEmpty else { return write(t) }
        _ = ask("clear", nil); cached = nil
        guard let left = table() else { return false }
        if left[id] != nil { trouble = "钥匙串没让删，密钥还在"; return false }
        return true
    }
    private mutating func write(_ t: [String: String]) -> Bool {
        guard let d = try? JSONEncoder().encode(t) else { trouble = "没能存进钥匙串"; return false }
        if ask("save", d).0 == 0 { cached = t; trouble = ""; return true }
        // The old item is taken out before the new one goes in. If only the first half worked, put back what was there.
        if let old = cached, !old.isEmpty, let o = try? JSONEncoder().encode(old), ask("load", nil).0 == 2 { _ = ask("save", o) }
        trouble = "没能存进钥匙串，原来的密钥没有动"
        return false
    }
}

enum Prefs {
    static let d = UserDefaults.standard
    /// The hidden test instance must not touch the settings or the screen of the one in use.
    #if DEV
    static let headless = CommandLine.arguments.contains("--headless")
    static let lane = CommandLine.arguments.first { $0.hasPrefix("--lane=") }.map { String($0.dropFirst(7)) } ?? ""
    #else
    static let headless = false
    static let lane = ""
    #endif
    static var testFront = false
    /// Apps the person has switched off, by bundle identifier: never captured, read or operated.
    /// Nothing is off to begin with, and only the settings can change it.
    nonisolated(unsafe) private static var testHidden: [String] = []
    static var hidden: [String] {
        get { headless ? testHidden : d.stringArray(forKey: "hidden") ?? [] }
        set { if headless { testHidden = newValue } else { d.set(newValue, forKey: "hidden") }; Task { @MainActor in Matters.shared.sweep() } }
    }
    /// Which model decides, and what the two places hold. The keys are not kept here.
    nonisolated(unsafe) private static var testMain: Profile?, testOther: Profile?, testBrain = "deepseek"
    static var brain: String {
        get { headless ? testBrain : d.string(forKey: "brain") ?? "deepseek" }
        set { if headless { testBrain = newValue } else { d.set(newValue, forKey: "brain") } }
    }
    /// Nil as long as the first place holds DeepSeek as it came.
    static var main: Profile? {
        get { headless ? testMain : d.data(forKey: "main").flatMap { try? JSONDecoder().decode(Profile.self, from: $0) } }
        set { if headless { testMain = newValue } else { d.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "main") } }
    }
    static var other: Profile? {
        get { headless ? testOther : d.data(forKey: "other").flatMap { try? JSONDecoder().decode(Profile.self, from: $0) } }
        set { if headless { testOther = newValue } else { d.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "other") } }
    }
    static var keyed: [String]? {
        get { d.stringArray(forKey: "keyed") }
        set { if !headless { d.set(newValue, forKey: "keyed") } }
    }
    /// Words the person uses often; dictation is checked against them by sound.
    static var words: [String] {
        get { headless ? Hearing.common : d.stringArray(forKey: "words") ?? Hearing.common }
        set { if !headless { d.set(newValue, forKey: "words") } }
    }
    /// Read speech with the model on this Mac rather than the system's dictation, whenever it is there.
    nonisolated(unsafe) static var testEar = true
    static var betterEar: Bool {
        get { headless ? testEar : d.object(forKey: "betterEar") as? Bool ?? true }
        set { if headless { testEar = newValue } else { d.set(newValue, forKey: "betterEar") } }
    }
    /// The person paused or removed the speech model: it is not fetched again unasked. Kept in memory for tests, whose settings are the person's own otherwise.
    nonisolated(unsafe) static var testDeclined = false
    static var earDeclined: Bool {
        get { headless ? testDeclined : d.bool(forKey: "earDeclined") }
        set { if headless { testDeclined = newValue } else { d.set(newValue, forKey: "earDeclined") } }
    }
    /// The person has been told, once, what is being fetched and why.
    static var earTold: Bool { get { d.bool(forKey: "earTold") } set { if !headless { d.set(newValue, forKey: "earTold") } } }
    /// Go by the owner's voice, once it has been learned.
    static var onlyMe: Bool {
        get { headless || d.object(forKey: "onlyMe") as? Bool ?? true }
        set { if !headless { d.set(newValue, forKey: "onlyMe") } }
    }
    /// Where messages may go out without asking each time: apps by name, sites by address. "*" is everywhere.
    nonisolated(unsafe) static var testDirect: [String] = []
    static var direct: [String] {
        get { headless ? testDirect : d.stringArray(forKey: "direct") ?? [] }
        set { if headless { testDirect = newValue } else { d.set(newValue, forKey: "direct") } }
    }
    static func sendsDirect(_ place: String?) -> Bool { let l = direct; return l.contains("*") || place.map { p in l.contains { $0.lowercased() == p.lowercased() } } == true }
    /// Real pointer use. Off: the physical mouse is never moved.
    static var borrowPointer: Bool {
        get { d.bool(forKey: "borrowPointer") }
        set { d.set(newValue, forKey: "borrowPointer") }
    }
    /// Whether opening an app also brings it to the front.
    static var bringFront: Bool {
        get { headless ? testFront : d.object(forKey: "bringFront") as? Bool ?? true }
        set { if headless { testFront = newValue } else { d.set(newValue, forKey: "bringFront") } }
    }
    /// Opening the app is asking for it: it starts listening at once.
    static var listenOnOpen: Bool {
        get { !headless && (d.object(forKey: "listenOnOpen") as? Bool ?? true) }
        set { if !headless { d.set(newValue, forKey: "listenOnOpen") } }
    }
    static var inDock: Bool {
        get { !headless && (d.object(forKey: "inDock") as? Bool ?? true) }
        set { if !headless { d.set(newValue, forKey: "inDock") } }
    }
    /// Yuan one task may cost before Dive stops to ask.
    static var taskLimit: Double {
        get { headless ? 5 : d.object(forKey: "taskLimit") as? Double ?? 2 }
        set { if !headless { d.set(newValue, forKey: "taskLimit") } }
    }
    /// How large Dive's own words are: 1 is as designed.
    nonisolated(unsafe) private static var testLetters = 1.0
    static var letters: Double {
        get { headless ? testLetters : min(3, max(0.8, d.object(forKey: "letters") as? Double ?? 1)) }
        set { if headless { testLetters = newValue } else { d.set(newValue, forKey: "letters") } }
    }
    static var showCursor: Bool {
        get { !headless && (d.object(forKey: "showCursor") as? Bool ?? true) }
        set { d.set(newValue, forKey: "showCursor") }
    }
    static func isHidden(_ app: NSRunningApplication?) -> Bool { isHidden(app?.bundleIdentifier) }
    /// The helpers of an app belong to it; "com.tencent.qqmusic" does not belong to "com.tencent.qq".
    static func isHidden(_ id: String?) -> Bool {
        guard let id = id?.lowercased(), !id.isEmpty else { return false }
        return hidden.contains { let h = $0.lowercased(); return id == h || id.hasPrefix(h + ".") }
    }
}

/// Local JSONL trace. Never holds the key or images.
final class Trace {
    static let shared = Trace()
    let url: URL
    private let q = DispatchQueue(label: "dive.trace")
    private init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Dive")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        url = dir.appendingPathComponent(CommandLine.arguments.contains("--selftest") ? "selftest.jsonl" : Prefs.headless ? "test\(Prefs.lane).jsonl" : "trace.jsonl")
        // Kept for a week, then gone.
        if let d = try? Data(contentsOf: url), let text = String(data: d, encoding: .utf8) {
            let oldest = (Date().timeIntervalSince1970 - 7 * 86400) * 1000, all = text.split(separator: "\n")
            var keep = all.filter { l in
                guard let r = l.range(of: "\"t\":", options: .backwards), let t = Double(l[r.upperBound...].prefix { $0.isNumber }) else { return true }
                return t >= oldest
            }
            while keep.reduce(0, { $0 + $1.utf8.count }) > 8_000_000 { keep.removeFirst(keep.count / 2) }
            if keep.count < all.count { try? Data((keep.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        }
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
    }
    func log(_ kind: String, _ f: [String: Any] = [:]) {
        var o = f
        o["k"] = kind
        o["t"] = Int(Date().timeIntervalSince1970 * 1000)
        q.async { [url] in
            guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]),
                  let h = try? FileHandle(forWritingTo: url) else { return }
            h.seekToEndOfFile(); h.write(d); h.write(Data([10])); try? h.close()
        }
    }
}
