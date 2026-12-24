import AppKit
import ApplicationServices

/// The tabs that are already open, in every window of every app Dive may see. A page the person has open is a fact like any other
/// window: told to the model by name, and reached by name.
final class Tabs: @unchecked Sendable {
    static let shared = Tabs()
    struct Tab { let pid: pid_t, app: String, window: AXUIElement, item: AXUIElement, title: String, on: Bool }
    private let l = NSLock()
    private var kept: [Tab] = [], at = 0.0, reading = false

    /// Reads one app. The bar is found near the top of the window; pages themselves are never searched.
    static func read(_ pid: pid_t, _ name: String) -> [Tab] {
        let a = AX.app(pid)
        var wins = AX.elems(a, kAXWindowsAttribute)
        for k in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] { if let w = AX.elem(a, k), !wins.contains(where: { CFEqual($0, w) }) { wins.append(w) } }
        var out: [Tab] = []
        for w in wins.prefix(12) {
            var q = [w], i = 0
            search: while i < q.count, i < 260 {
                let e = q[i]; i += 1
                let kids = AX.elems(e, kAXChildrenAttribute)
                let bar = kids.filter { AX.str($0, kAXSubroleAttribute) == "AXTabButton" }
                if !bar.isEmpty {
                    for t in bar {
                        let s = [kAXTitleAttribute, kAXDescriptionAttribute].map { AX.str(t, $0) }.first { !$0.isEmpty } ?? ""
                        if !s.isEmpty { out.append(Tab(pid: pid, app: name, window: w, item: t, title: s.oneLine, on: (AX.attr(t, kAXValueAttribute) as? NSNumber)?.intValue == 1)) }
                    }
                    break search
                }
                q += kids.filter { !["AXWebArea", "AXButton", "AXTextField", "AXMenuButton", "AXStaticText", "AXTable", "AXOutline", "AXList", "AXTextArea", "AXImage"].contains(AX.str($0, kAXRoleAttribute)) }
            }
        }
        return out
    }
    /// `only`: a test copy sees nothing but the app it was given.
    func refresh(only: Set<pid_t>?) async {
        guard l.withLock({ () -> Bool in guard !reading, nowMs() - at > 1500 else { return false }; reading = true; return true }) else { return }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !Prefs.isHidden($0) && (only == nil || only!.contains($0.processIdentifier)) }.map { ($0.processIdentifier, $0.localizedName ?? "") }
        let found = await withTaskGroup(of: (Int, [Tab]).self) { g in
            for (i, a) in apps.enumerated() { g.addTask(priority: .userInitiated) { (i, Self.read(a.0, a.1)) } }
            var all: [(Int, [Tab])] = []; for await x in g { all.append(x) }
            return all.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
        l.withLock { kept = found; at = nowMs(); reading = false }
    }
    func find(_ e: AXUIElement) -> Tab? { l.withLock { kept }.first { CFEqual($0.item, e) } }
    func titles(_ pid: pid_t) -> [String] { l.withLock { kept }.filter { $0.pid == pid }.prefix(30).map { "「\(Self.plain($0.title).clipped(32))」" } }
    /// One has just been closed: read them again next time, however recent the list is.
    func outdated() { l.withLock { at = 0 } }
    /// Counters in front of a title change by the minute and say nothing about which page it is.
    static func plain(_ s: String) -> String { s.replacingOccurrences(of: #"^\s*[\(（\[]\d+\+?[\)）\]]\s*"#, with: "", options: .regularExpression) }
    /// Those in other windows. The tabs of the window being worked in are listed with its controls.
    func line(besides w: AXUIElement?) -> String {
        let all = l.withLock { kept }.filter { t in w.map { !CFEqual($0, t.window) } ?? true }
        guard !all.isEmpty else { return "" }
        var out: [String] = []
        for (app, l) in Dictionary(grouping: all, by: \.app).sorted(by: { $0.key < $1.key }) {
            var seen = Set<String>()
            let names = l.map { Self.plain($0.title).clipped(32) }.filter { seen.insert($0).inserted }
            out.append("\(app)：" + names.prefix(30).map { "「\($0)」" }.joined() + (names.count > 30 ? "另有 \(names.count - 30) 个" : ""))
        }
        return "[其他窗口里开着的标签页] " + out.joined(separator: "；") + "\n"
    }
    #if DEV
    var count: [String: Int] { Dictionary(grouping: l.withLock { kept }, by: \.app).mapValues(\.count) }
    #endif
    func find(_ raw: String, only: Set<pid_t>?) -> Tab? {
        let q = Self.plain(raw).replacingOccurrences(of: "…", with: "").folded
        guard q.count >= 2 else { return nil }
        let all = l.withLock { kept }.filter { (only == nil || only!.contains($0.pid)) && !Prefs.isHidden(NSRunningApplication(processIdentifier: $0.pid)) }
        return all.first { Self.plain($0.title).folded == q } ?? all.first { $0.title.folded.contains(q) }
    }
}
