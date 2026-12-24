import CoreAudio
import Foundation

/// Other apps that record at the same time. The microphone is shared: Dive never steps aside for them.
/// This only remembers who began when, because a sentence said right after another app started recording
/// may well be meant for that app: dictation, a question to another assistant, a call just picked up.
@MainActor final class Company {
    static let shared = Company()
    struct One: Equatable {
        let pid: pid_t, name: String
        /// nil: it was already recording when Dive began to listen, so it says nothing about any one sentence.
        let since: Double?
        var until: Double?
    }
    private(set) var all: [One] = []
    private var fresh = true
    /// An app that has been recording for longer than this is part of the room.
    static let settled = 600_000.0

    /// Called when listening starts.
    func restart() { all = []; fresh = true }
    func update(_ now: [pid_t: String], at t: Double = nowMs()) {
        for i in all.indices where all[i].until == nil && now[all[i].pid] == nil { all[i].until = t }
        for (p, n) in now where !all.contains(where: { $0.pid == p && $0.until == nil }) { all.append(One(pid: p, name: n, since: fresh ? nil : t, until: nil)) }
        all.removeAll { t - ($0.until ?? t) > 60_000 }
        fresh = false
    }
    /// Apps that began recording not long ago and were still at it during a sentence that began at `at`.
    func beside(_ at: Double, now t: Double = nowMs()) -> [One] { all.filter { o in o.since.map { t - $0 < Self.settled } == true && (o.until ?? .infinity) > at } }
    /// The same as a plain fact, for whoever decides whom the sentence was for.
    func fact(_ at: Double, now t: Double = nowMs()) -> String {
        var seen = Set<String>()
        let l = beside(at, now: t).sorted { $0.since! > $1.since! }.filter { seen.insert($0.name).inserted }
        return l.isEmpty ? "" : "也在录音的应用：" + l.map { o in "\(o.name)（\(Self.ago(t - o.since!))开始录\(o.until == nil ? "" : "，刚停")）" }.joined(separator: "、")
    }
    private static func ago(_ ms: Double) -> String { ms < 90_000 ? "\(max(1, Int(ms / 1000))) 秒前" : "\(Int(ms / 60_000)) 分钟前" }

    // MARK: who is recording right now

    /// Always-on system listeners are nobody's conversation, and neither is a recording of the screen.
    private nonisolated static let system = ["com.apple.corespeechd", "com.apple.Siri", "com.apple.assistantd", "local.dive.agent", "com.apple.accessibility"]
    private nonisolated static let screen = ["replayd", "screencapture", "quickrecorder", "obsproject", "loom", "cleanshot", "screenflow", "camtasia", "quicktime", "screen-studio", "screenstudio", "kap", "capcut", "lemon", "bandicam"]

    nonisolated static func recording() -> [pid_t: String] {
        func get<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ d: T) -> T {
            var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), v = d, n = UInt32(MemoryLayout<T>.size)
            _ = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(o, &a, 0, nil, &n, $0) }
            return v
        }
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), n: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr, n > 0 else { return [:] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &ids) == noErr else { return [:] }
        var out: [pid_t: String] = [:]
        for id in ids where get(id, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0 {
            let p = get(id, kAudioProcessPropertyPID, pid_t(0)), b = get(id, kAudioProcessPropertyBundleID, "" as CFString) as String
            if p == getpid() || p <= 0 || system.contains(where: { b.hasPrefix($0) }) || screen.contains(where: { b.lowercased().contains($0) }) { continue }
            out[p] = name(p, b)
        }
        return out
    }
    /// The app a person would recognise: a helper deep inside a browser is still that browser.
    nonisolated static func name(_ pid: pid_t, _ bundle: String) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0, let n = app(in: String(cString: buf)) { return n }
        return bundle.split(separator: ".").last.map(String.init) ?? "别的应用"
    }
    nonisolated static func app(in path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return nil }
        let n = FileManager.default.displayName(atPath: String(path[..<r.lowerBound]) + ".app")
        return n.hasSuffix(".app") ? String(n.dropLast(4)) : n
    }
}
