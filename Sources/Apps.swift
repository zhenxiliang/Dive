import AppKit

struct InstalledApp { let name: String; let url: URL; let aliases: [String] }

enum Apps {
    private static let lock = NSLock()
    private static var cache: [InstalledApp] = [], stamp = "", asked = 0.0
    private static let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", FileManager.default.homeDirectoryForCurrentUser.path + "/Applications", "/System/Library/CoreServices"]

    static func installed() -> [InstalledApp] {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        // Installing or removing something changes its folder; looked at no more than twice a minute.
        if !cache.isEmpty, nowMs() - asked < 30_000 { return cache }
        asked = nowMs()
        let now = folders.map { "\(((try? fm.attributesOfItem(atPath: $0))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)" }.joined(separator: "|")
        if !cache.isEmpty, now == stamp { return cache }
        stamp = now; names = []
        var out: [InstalledApp] = []
        for dir in folders {
            for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".app") {
                if dir.hasSuffix("CoreServices") && f != "Finder.app" { continue }
                let url = URL(fileURLWithPath: dir + "/" + f)
                let base = String(f.dropLast(4))
                var names = [base]
                let shown = fm.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
                names.append(shown)
                if let b = Bundle(url: url) {
                    for k in ["CFBundleDisplayName", "CFBundleName"] {
                        if let s = b.localizedInfoDictionary?[k] as? String { names.append(s) }
                        if let s = b.infoDictionary?[k] as? String { names.append(s) }
                    }
                    if let p = b.path(forResource: "InfoPlist", ofType: "strings", inDirectory: nil, forLocalization: "zh-Hans") ?? b.path(forResource: "InfoPlist", ofType: "strings", inDirectory: nil, forLocalization: "zh_CN"),
                       let d = NSDictionary(contentsOfFile: p) {
                        for k in ["CFBundleDisplayName", "CFBundleName"] { if let s = d[k] as? String { names.append(s) } }
                    }
                }
                out.append(InstalledApp(name: shown, url: url, aliases: Array(Set(names.map(\.folded))).filter { !$0.isEmpty }))
            }
        }
        cache = out
        return out
    }
    private static var names: [String] = []
    /// Apps that have come up in the last quarter of an hour, by the names they show.
    nonisolated(unsafe) private static var spokenOf: [(String, Double)] = []
    static var lately: [String] { lock.withLock { spokenOf.filter { nowMs() - $0.1 < 900_000 }.map(\.0) } }
    static func mentioned(in s: String) {
        let f = s.folded; guard f.count > 1 else { return }
        for w in titles where w.folded.count > 2 && f.contains(w.folded) { lock.withLock { spokenOf.removeAll { $0.0 == w }; spokenOf.append((w, nowMs())); if spokenOf.count > 12 { spokenOf.removeFirst() } } }
    }
    /// The installed apps by the names they show.
    static var titles: [String] { installed().map(\.name) }
    /// Every way an app is called out loud, system apps included.
    static var spokenNames: [String] {
        let all = installed()
        return lock.withLock {
            if names.isEmpty { names = Array(Set(all.flatMap(\.aliases) + spoken.filter { k, v in all.contains { $0.aliases.contains(v) } }.map(\.key))).filter { $0.count >= 2 } }
            return names
        }
    }
    /// As they are written, those now running first and Apple's small tools left out.
    static var shownNames: [String] {
        let on = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }.compactMap(\.localizedName)
        let mine = installed().filter { !$0.url.path.contains("/Utilities/") && $0.url.path.hasPrefix("/Applications/") }.map(\.name).sorted()
        var seen = Set<String>()
        return (["访达", "备忘录", "日历", "计算器", "系统设置", "无边记", "提醒事项", "活动监视器", "终端"] + on.sorted() + mine).filter { seen.insert($0.lowercased()).inserted }
    }
    private static let spoken: [String: String] = [
        "微信": "wechat", "浏览器": "googlechrome", "谷歌浏览器": "googlechrome", "chrome": "googlechrome", "访达": "finder", "终端": "terminal",
        "计算器": "calculator", "备忘录": "notes", "日历": "calendar", "系统设置": "systemsettings", "设置": "systemsettings", "文本编辑": "textedit",
        "地图": "maps", "照片": "photos", "音乐": "music", "邮件": "mail", "提醒事项": "reminders", "时钟": "clock", "钉钉": "dingtalk", "飞书": "lark",
        "豆包": "doubao", "千问": "qianwen", "b站": "哔哩哔哩", "bilibili": "哔哩哔哩", "qq音乐": "qqmusic", "剪映": "videofusionmacos", "无边记": "freeform", "预览": "preview",
    ]
    /// Only a name that leaves no doubt, allowing for the way dictation spells foreign ones.
    static func exact(_ raw: String) -> InstalledApp? {
        let q = raw.folded, all = installed()
        guard !q.isEmpty else { return nil }
        for t in [q, spoken[q] ?? q] { if let a = all.first(where: { $0.aliases.contains(t) }) { return a } }
        // 无边际 sounds just like 无边记.
        if let n = Hearing.app("打开" + raw), n.heard.folded == q { return exact(n.maybe) }
        guard raw.count <= 10, let h = Hearing.hints(raw, words: ["Chrome", "YouTube", "DeepSeek", "ChatGPT", "Claude"]).first, h.heard.folded == q else { return nil }
        return all.first { $0.aliases.contains(h.maybe.folded) || $0.aliases.contains(spoken[h.maybe.folded] ?? "-") }
    }
    static func find(_ raw: String) -> InstalledApp? {
        let q = raw.folded
        guard !q.isEmpty else { return nil }
        let all = installed()
        let tries = [q, spoken[q] ?? q]
        for t in tries { if let a = all.first(where: { $0.aliases.contains(t) }) { return a } }
        for t in tries where t.count >= 2 {
            let hits = all.filter { $0.aliases.contains { $0.hasPrefix(t) || (t.count >= 3 && $0.contains(t)) } }
            if let a = hits.min(by: { $0.name.count < $1.name.count }) { return a }
        }
        // Last resort: a name that sounds the same, as when dictation writes Croom for Chrome.
        if let h = Hearing.hints(raw, words: ["Chrome", "YouTube", "DeepSeek", "ChatGPT", "Claude"]).first?.maybe, h.folded != q { return find(h) }
        let near = all.filter { a in ([a.name] + a.aliases).contains { $0.split(separator: " ").contains { Hearing.alike(q, String($0)) } } }
        return near.count == 1 ? near[0] : nil
    }
    static func running(_ raw: String) -> NSRunningApplication? {
        let q = raw.folded
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        if let u = find(raw)?.url, let r = apps.first(where: { $0.bundleURL?.standardizedFileURL == u.standardizedFileURL }) { return r }
        if Prefs.headless, let lab = NSWorkspace.shared.runningApplications.last(where: { $0.localizedName == raw && raw.hasSuffix("Lab") && !$0.isTerminated }) { return lab }
        return apps.first { ($0.localizedName ?? "").folded == q } ?? apps.first { q.count >= 2 && ($0.localizedName ?? "").folded.contains(q) }
    }

    /// The app whose window lies right behind Dive's own: what the person was looking at.
    static func behind() -> NSRunningApplication? {
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in l where ((w[kCGWindowLayer as String] as? Int) ?? 1) == 0 {
            guard let p = w[kCGWindowOwnerPID as String] as? pid_t, p != getpid(), let a = NSRunningApplication(processIdentifier: p), a.activationPolicy == .regular, !a.isHidden else { continue }
            return a
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
    }
    /// What is open: one entry per window in sight, then those on other desktops or minimised.
    /// `only`: for tests, which name no window but their own.
    static func windows(only: Set<pid_t>? = nil) -> [String] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let screens = LiveView.displays()
        var out: [String] = [], away: [String] = []
        for w in list where ((w[kCGWindowLayer as String] as? Int) ?? 1) == 0 {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(), only?.contains(pid) != false, let owner = w[kCGWindowOwnerName as String] as? String,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b), f.width > 120, f.height > 80 else { continue }
            let app = NSRunningApplication(processIdentifier: pid)
            guard !Prefs.isHidden(app) else { continue }
            let t = ((w[kCGWindowName as String] as? String) ?? "").oneLine, shown = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
            // Apps keep unnamed windows of their own out of sight; the person never opened those.
            if !shown, t.isEmpty || app?.activationPolicy != .regular { continue }
            let name = t.isEmpty || t == owner ? owner : "\(owner)「\(t.clipped(40))」"
            if shown {
                let d = (screens.firstIndex { $0.contains(CGPoint(x: f.midX, y: f.midY)) } ?? 0) + 1
                if out.count < 14 { out.append("屏\(d) \(name)") }
            } else if away.count < 14, !away.contains(name) { away.append(name) }
        }
        return out + (away.isEmpty ? [] : ["不在眼前（在别的桌面或收起来了）：" + away.joined(separator: "、")])
    }
}
