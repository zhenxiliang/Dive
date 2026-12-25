import AppKit
import CryptoKit
import Security

/// Newer versions, from the project's releases page. Nothing is replaced unless the person says so, and only by a program
/// signed with the very certificate this one is signed with: whoever gets hold of the page still cannot put anything else here.
@MainActor final class Updates: ObservableObject {
    enum State: Equatable { case idle, checking, latest, found, fetching(Double), placing, failed(String) }
    struct Offer: Equatable, Sendable { let version: String, notes: String, link: URL, size: Int64, sum: String }
    static let shared = Updates()
    @Published private(set) var state = State.idle
    @Published private(set) var offer: Offer?
    private var job: Task<Void, Never>?, clock: Timer?

    /// The small package: the app without the speech model, which stays where it is.
    nonisolated static let package = "Dive-update.zip"
    nonisolated static let page = URL(string: "https://github.com/zhenxiliang/Dive/releases/latest")!
    nonisolated private static let feed = URL(string: "https://api.github.com/repos/zhenxiliang/Dive/releases/latest")!
    nonisolated static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    static var auto: Bool { get { Prefs.d.object(forKey: "autoUpdate") as? Bool ?? true } set { Prefs.d.set(newValue, forKey: "autoUpdate") } }

    /// Once a day at most, and only to ask which version is the newest.
    func start() {
        guard clock == nil else { return }
        let t = Timer(timeInterval: 3600, repeats: true) { _ in Task { @MainActor in Updates.shared.daily() } }
        RunLoop.main.add(t, forMode: .common); clock = t
        Task { try? await Task.sleep(for: .seconds(15)); daily() }
    }
    private func daily() {
        guard Self.auto, offer == nil, job == nil, Date().timeIntervalSince1970 - Prefs.d.double(forKey: "updateAsked") > 86_000 else { return }
        check(quiet: true)
    }
    func check(quiet: Bool = false) {
        guard job == nil else { return }
        if !quiet { state = .checking }
        job = Task {
            defer { job = nil }
            do {
                let o = try await Self.newest(Self.feed)
                Prefs.d.set(Date().timeIntervalSince1970, forKey: "updateAsked")
                offer = o; state = o == nil ? (quiet ? .idle : .latest) : .found
            } catch { state = quiet ? .idle : .failed("连不上 GitHub，看看网络，过一会儿再试") }
        }
    }
    func install() {
        guard job == nil, let o = offer else { return }
        state = .fetching(0)
        job = Task {
            defer { job = nil }
            do {
                let app = Bundle.main.bundleURL
                guard Self.replaceable(app) else { throw Trouble("先把 Dive 拖进“应用程序”文件夹，从那里打开再更新") }
                let new = try await Self.fetch(o) { p in Task { @MainActor in if case .fetching = self.state { self.state = .fetching(p) } } }
                defer { try? FileManager.default.removeItem(at: new.deletingLastPathComponent()) }
                state = .placing
                try await Task.detached { try Self.place(new, over: app, newer: Self.current) }.value
                Trace.shared.log("updated", ["to": o.version])
                Self.reopen(app)
            } catch is CancellationError { state = .found }
            catch { state = (error as? URLError)?.code == .cancelled ? .found : .failed((error as? Trouble)?.why ?? "没下完，看看网络再试一次") }
        }
    }
    func cancel() { job?.cancel() }

    struct Trouble: Error { let why: String; init(_ s: String) { why = s } }
    nonisolated static func newer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }
    /// The newest release, if it is newer than this one and has a package to update from.
    nonisolated static func newest(_ from: URL, than own: String = current) async throws -> Offer? {
        var r = URLRequest(url: from, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12); r.setValue("Dive", forHTTPHeaderField: "User-Agent"); r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (d, a) = try await URLSession.shared.data(for: r)
        guard (a as? HTTPURLResponse)?.statusCode == 200, let o = try JSONSerialization.jsonObject(with: d) as? [String: Any], let tag = o["tag_name"] as? String else { throw URLError(.badServerResponse) }
        let v = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        guard newer(v, than: own), let x = (o["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == package }), let u = (x["browser_download_url"] as? String).flatMap(URL.init(string:)) else { return nil }
        return Offer(version: v, notes: (o["body"] as? String ?? "").clipped(4000), link: u, size: (x["size"] as? NSNumber)?.int64Value ?? 0, sum: (x["digest"] as? String ?? "").replacingOccurrences(of: "sha256:", with: ""))
    }
    /// Downloads and unpacks it into a folder of its own. Returns the app inside.
    nonisolated static func fetch(_ o: Offer, _ tell: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dive-update-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            guard o.size > 0, o.size < 400 << 20 else { throw Trouble("更新包的大小不对，没有安装") }
            let zip = dir.appendingPathComponent("d.zip"), (bytes, a) = try await URLSession.shared.bytes(from: o.link)
            guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            FileManager.default.createFile(atPath: zip.path, contents: nil)
            let f = try FileHandle(forWritingTo: zip); var h = SHA256(), part = Data(), got: Int64 = 0
            func flush() throws { try f.write(contentsOf: part); h.update(data: part); got += Int64(part.count); part.removeAll(keepingCapacity: true); tell(min(1, Double(got) / Double(o.size))) }
            for try await b in bytes { part.append(b); if part.count >= 1 << 19 { try flush(); if got > o.size { break } } }
            try flush(); try f.close()
            guard got == o.size, o.sum.isEmpty || o.sum.lowercased() == h.finalize().map({ String(format: "%02x", $0) }).joined() else { throw Trouble("下载的文件和发布的不一样，没有安装") }
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-x", "-k", zip.path, dir.path]; try p.run(); p.waitUntilExit()
            let app = dir.appendingPathComponent("Dive.app")
            guard p.terminationStatus == 0, FileManager.default.fileExists(atPath: app.path) else { throw Trouble("更新包打不开，没有安装") }
            return app
        } catch { try? FileManager.default.removeItem(at: dir); throw error }
    }
    /// Whole, untouched, and signed as this very program is.
    nonisolated static func trusted(_ app: URL) -> Bool {
        var me: SecCode?, own: SecStaticCode?, need: SecRequirement?, it: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &own) == errSecSuccess, let own, SecCodeCopyDesignatedRequirement(own, [], &need) == errSecSuccess, let need,
              SecStaticCodeCreateWithPath(app as CFURL, [], &it) == errSecSuccess, let it else { return false }
        return SecStaticCodeCheckValidity(it, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSRestrictSymlinks), need) == errSecSuccess
    }
    nonisolated static func replaceable(_ app: URL) -> Bool { app.pathExtension == "app" && !app.path.contains("/AppTranslocation/") && !app.path.hasPrefix("/Volumes/") && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) }
    /// Put beside the old one first, checked there, and only then exchanged: a failure halfway leaves the old one as it was.
    nonisolated static func place(_ new: URL, over app: URL, newer than: String) throws {
        let fm = FileManager.default, dir = app.deletingLastPathComponent(), next = dir.appendingPathComponent(".Dive.new.app"), old = dir.appendingPathComponent(".Dive.old.app")
        try? fm.removeItem(at: next); try? fm.removeItem(at: old)
        do {
            try fm.copyItem(at: new, to: next)
            guard trusted(next) else { throw Trouble("这个更新不是原作者签名的，没有安装") }
            let v = NSDictionary(contentsOf: next.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String ?? ""
            guard newer(v, than: than) else { throw Trouble("更新包里的版本不比现在的新，没有安装") }
        } catch { try? fm.removeItem(at: next); throw error is Trouble ? error : Trouble("放不进去：\(error.localizedDescription)") }
        do { try fm.moveItem(at: app, to: old) } catch { try? fm.removeItem(at: next); throw Trouble("换不了旧版：\(error.localizedDescription)") }
        do { try fm.moveItem(at: next, to: app) } catch { try? fm.moveItem(at: old, to: app); try? fm.removeItem(at: next); throw Trouble("换不上新版，旧版还在") }
        try? fm.removeItem(at: old)
    }
    /// Waits for this one to be gone, then opens what stands in its place.
    static func reopen(_ app: URL) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "n=0; while kill -0 \"$1\" 2>/dev/null && [ $n -lt 100 ]; do sleep 0.1; n=$((n+1)); done; a=$2; shift 2; exec /usr/bin/open \"$a\" \"$@\"", "sh", "\(getpid())", app.path] + (Prefs.headless ? ["-n", "-g", "--args"] + CommandLine.arguments.dropFirst() : [])
        try? p.run(); NSApp.terminate(nil)
    }
}
