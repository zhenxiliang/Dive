import os
import AppKit
import Carbon.HIToolbox

/// Every event here goes to one process. The physical pointer only moves inside `borrowed`.
enum Input {
    private static let src = CGEventSource(stateID: .privateState)

    /// Seconds since the person last touched the mouse or keyboard (synthetic events do not count).
    static func idle() -> Double {
        [CGEventType.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown]
            .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 99
    }
    static func typing() -> Double { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) }
    static func idleHard() -> Double {
        [CGEventType.leftMouseDown, .rightMouseDown, .keyDown].map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 99
    }

    // Chromium drops process-targeted mouse events unless they carry the window number and a window-local position.
    private typealias LocFn = @convention(c) (CGEvent, CGPoint) -> Void
    private static let setLocal: LocFn? = {
        let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        return (dlsym(sky, "CGEventSetWindowLocation") ?? dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation")).map { unsafeBitCast($0, to: LocFn.self) }
    }()
    // AppKit ignores clicks and drags in windows of inactive apps. This tells one app that its window has focus,
    // without bringing it forward or taking focus from the app the person is using.
    private typealias PSNFn = @convention(c) (pid_t, UnsafeMutablePointer<UInt64>) -> OSStatus
    private typealias RecFn = @convention(c) (UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt8>) -> Int32
    private static let psnOf: PSNFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "GetProcessForPID").map { unsafeBitCast($0, to: PSNFn.self) }
    private static let postRecord: RecFn? = dlsym(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY), "SLPSPostEventRecordTo").map { unsafeBitCast($0, to: RecFn.self) }
    private static var quiet: (pid: pid_t, wid: CGWindowID, seq: Int, at: Double)?
    /// Any app switch by the person silently cancels the borrowed focus, so it has to be claimed again afterwards.
    private static var switches = 0
    private static var used: [pid_t] = []
    private static let watcher: NSObjectProtocol = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { n in
        switches += 1
        if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.activationPolicy == .regular { used.removeAll { $0 == a.processIdentifier }; used.append(a.processIdentifier); if used.count > 20 { used.removeFirst() } }
    }
    static func watch() { _ = watcher; if let a = NSWorkspace.shared.frontmostApplication, a.activationPolicy == .regular { used.append(a.processIdentifier) } }
    /// The app the person was last working in.
    static func lastUsed(not pid: pid_t) -> NSRunningApplication? { used.reversed().filter { $0 != pid }.lazy.compactMap { NSRunningApplication(processIdentifier: $0) }.first { !$0.isTerminated } }
    private static func record(_ pid: pid_t, _ wid: CGWindowID, _ edit: (inout [UInt8]) -> Void) {
        guard let psnOf, let postRecord else { return }
        var psn: UInt64 = 0
        guard psnOf(pid, &psn) == noErr else { return }
        var b = [UInt8](repeating: 0, count: 0xf8)
        b[0x04] = 0xf8
        withUnsafeBytes(of: wid) { for i in 0..<4 { b[0x3c + i] = $0[i] } }
        edit(&b)
        _ = postRecord(&psn, &b)
    }
    static func focusQuietly(_ pid: pid_t, _ wid: CGWindowID) async {
        guard wid != 0, NSWorkspace.shared.frontmostApplication?.processIdentifier != pid else { return }
        _ = watcher
        if let q = quiet, q.pid == pid, q.wid == wid, q.seq == switches, nowMs() - q.at < 4000 { return }
        if let q = quiet, q.pid != pid || q.wid != wid { unfocus() }
        let again = quiet != nil
        record(pid, wid) { $0[0x08] = 0x0d; $0[0x8a] = 0x01 }
        for k: UInt8 in [1, 2] { record(pid, wid) { b in b[0x08] = k; b[0x3a] = 0x10; for i in 0x20..<0x30 { b[i] = 0xff } } }
        quiet = (pid, wid, switches, nowMs())
        await nap(again ? 8 : 30)
    }
    static func unfocus() {
        guard let q = quiet else { return }
        quiet = nil
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != q.pid { record(q.pid, q.wid) { $0[0x08] = 0x0d; $0[0x8a] = 0x02 } }
    }

    struct Spot { let id: CGWindowID; let frame: CGRect }
    /// Topmost window of the process under a point: a menu or popup, otherwise the given window.
    static func spot(_ p: CGPoint, pid: pid_t, fallback: CGWindowID) -> Spot {
        var best = Spot(id: fallback, frame: .zero), other: Spot?
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return best }
        for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == pid {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b), let id = w[kCGWindowNumber as String] as? CGWindowID else { continue }
            let layer = (w[kCGWindowLayer as String] as? Int) ?? 0, alpha = (w[kCGWindowAlpha as String] as? Double) ?? 1
            if layer > 0 && alpha > 0.05 && f.contains(p) && f.width * f.height < 1_200_000 { return Spot(id: id, frame: f) }
            if id == fallback { best = Spot(id: id, frame: f) } else if other == nil && f.contains(p) { other = Spot(id: id, frame: f) }
        }
        if best.frame == .zero, fallback != 0, let d = (CGWindowListCreateDescriptionFromArray([UnsafeRawPointer(bitPattern: UInt(fallback))].withUnsafeBufferPointer { CFArrayCreate(nil, UnsafeMutablePointer(mutating: $0.baseAddress!), 1, nil) }) as? [[String: Any]])?.first,
           let b = d[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) { best = Spot(id: fallback, frame: f) }
        return best.frame.contains(p) ? best : other ?? best
    }
    private static let kinds: [CGEventType: NSEvent.EventType] = [
        .mouseMoved: .mouseMoved, .leftMouseDown: .leftMouseDown, .leftMouseUp: .leftMouseUp, .leftMouseDragged: .leftMouseDragged, .rightMouseDown: .rightMouseDown, .rightMouseUp: .rightMouseUp, .rightMouseDragged: .rightMouseDragged,
        .otherMouseDown: .otherMouseDown, .otherMouseUp: .otherMouseUp, .otherMouseDragged: .otherMouseDragged,
    ]
    private static var serial = 1000
    private static func aim(_ e: CGEvent, _ p: CGPoint, _ w: Spot, _ pid: pid_t) {
        e.location = p
        for f in [CGEventField.mouseEventWindowUnderMousePointer, .mouseEventWindowUnderMousePointerThatCanHandleThisEvent, CGEventField(rawValue: 51)!] { e.setIntegerValueField(f, value: Int64(w.id)) }
        e.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))
        setLocal?(e, CGPoint(x: p.x - w.frame.minX, y: p.y - w.frame.minY))
        e.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }
    /// `w == nil` builds a plain event for the real pointer.
    private static func mouse(_ t: CGEventType, _ p: CGPoint, _ b: CGMouseButton, _ w: Spot?, _ pid: pid_t = 0, clicks: Int = 1) -> CGEvent? {
        guard let w, w.id != 0 else {
            let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: b)
            e?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)); if !mods.isEmpty { e?.flags = mods }
            return e
        }
        serial += 1
        let down = t == .leftMouseDown || t == .rightMouseDown || t == .otherMouseDown || t == .leftMouseDragged
        guard let k = kinds[t], let e = NSEvent.mouseEvent(with: k, location: CGPoint(x: p.x - w.frame.minX, y: w.frame.maxY - p.y), modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(mods.rawValue)), timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: Int(w.id), context: nil, eventNumber: serial, clickCount: clicks, pressure: down ? 1 : 0)?.cgEvent else { return nil }
        e.setIntegerValueField(.mouseEventSubtype, value: 3)
        if b == .center { e.setIntegerValueField(.mouseEventButtonNumber, value: 2) }
        aim(e, p, w, pid)
        return e
    }
    private static func nap(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    /// Taken back at once on stop or a change of mind. What has not yet been pressed, never is.
    final class Lease: @unchecked Sendable {
        private let l = NSLock(); private var gone = false
        func revoke() { l.withLock { gone = true } }
        var valid: Bool { l.withLock { !gone } }
    }
    @TaskLocal static var lease: Lease?
    static var allowed: Bool { lease?.valid ?? true }
    static func click(_ p: CGPoint, pid: pid_t, window: CGWindowID, count: Int = 1, right: Bool = false, drift: CGVector = .zero, aim: (() async -> (CGPoint, CGVector))? = nil) async {
        let b: CGMouseButton = right ? .right : .left
        let d: CGEventType = right ? .rightMouseDown : .leftMouseDown, u: CGEventType = right ? .rightMouseUp : .leftMouseUp
        let real = Prefs.borrowPointer && idle() > 0.8
        if !real { await focusQuietly(pid, window) }
        // Aimed last, when nothing slow is left between looking and pressing.
        var p = p, drift = drift
        if let aim { (p, drift) = await aim() }
        guard allowed else { return }
        let w = real ? nil : spot(p, pid: pid, fallback: window)
        let run: () async -> Void = {
            let send: (CGEvent?) -> Void = { e in if real { e?.post(tap: .cghidEventTap) } else { e?.postToPid(pid) } }
            send(mouse(.mouseMoved, p, b, w, pid, clicks: 0)); await nap(10)
            for i in 1...max(1, count) {
                guard allowed else { return }
                send(mouse(d, p, b, w, pid, clicks: i)); await nap(24)
                // Let go where it will be by then, so press and release land on the same thing.
                send(mouse(u, CGPoint(x: p.x + drift.dx * 24, y: p.y + drift.dy * 24), b, w, pid, clicks: i))
                if i < count { await nap(45) }
            }
        }
        if real { await borrowed(p, run) } else { await run() }
    }
    /// Opt-in only: moves the real pointer, acts, and puts it back.
    private static func borrowed(_ p: CGPoint, _ work: () async -> Void) async {
        let home = CGEvent(source: nil)?.location
        CGWarpMouseCursorPosition(p)
        await nap(14)
        await work()
        await nap(14)
        if let home { CGWarpMouseCursorPosition(home) }
    }

    /// A bare click with no focus claimed beforehand; tests only.
    static func raw(_ p: CGPoint, pid: pid_t, window: CGWindowID) async {
        let w = spot(p, pid: pid, fallback: window)
        mouse(.leftMouseDown, p, .left, w, pid)?.postToPid(pid); await nap(40)
        mouse(.leftMouseUp, p, .left, w, pid)?.postToPid(pid); await nap(20)
    }
    static func stroke(_ pts: [CGPoint], pid: pid_t, window: CGWindowID, live: @escaping () -> Bool) async {
        guard pts.count > 1 else { return }
        let real = Prefs.borrowPointer && idle() > 0.8
        if !real { await focusQuietly(pid, window) }
        let run: () async -> Void = {
            let send: (CGEvent?) -> Void = { e in if real { e?.post(tap: .cghidEventTap) } else { e?.postToPid(pid) } }
            let wid = real ? nil : spot(pts[0], pid: pid, fallback: window)
            send(mouse(.mouseMoved, pts[0], .left, wid, pid, clicks: 0)); await nap(10)
            send(mouse(.leftMouseDown, pts[0], .left, wid, pid)); await nap(18)
            var at = pts[0]
            outer: for q in pts.dropFirst() {
                let n = max(1, Int(hypot(q.x - at.x, q.y - at.y) / 14))
                for i in 1...n {
                    if !live() { break outer }
                    let k = CGFloat(i) / CGFloat(n)
                    send(mouse(.leftMouseDragged, CGPoint(x: at.x + (q.x - at.x) * k, y: at.y + (q.y - at.y) * k), .left, wid, pid))
                    await nap(5)
                }
                at = q
            }
            // Always release, even when interrupted.
            await nap(12); send(mouse(.leftMouseUp, at, .left, wid, pid))
        }
        if real { await borrowed(pts[0], run) } else { await run() }
    }

    /// Press, wait to be taken hold of, pull free, travel, come to rest, let go. Lists want the wait, drop targets want the rest,
    /// and canvases read how far each event moved.
    static func drag(_ a: CGPoint, _ b: CGPoint, pid: pid_t, window: CGWindowID, hold: Int = 160, real: Bool = false, live: @escaping () -> Bool) async {
        if !real { await focusQuietly(pid, window) }
        let run: () async -> Void = {
            let send: (CGEvent?) -> Void = { e in if real { e?.post(tap: .cghidEventTap) } else { e?.postToPid(pid) } }
            let wid = real ? nil : spot(a, pid: pid, fallback: window)
            send(mouse(.mouseMoved, a, .left, wid, pid, clicks: 0)); await nap(30)
            send(mouse(.leftMouseDown, a, .left, wid, pid)); await nap(hold)
            var at = a
            func move(_ p: CGPoint, _ ms: Int) async {
                let e = mouse(.leftMouseDragged, p, .left, wid, pid)
                e?.setIntegerValueField(.mouseEventDeltaX, value: Int64((p.x - at.x).rounded())); e?.setIntegerValueField(.mouseEventDeltaY, value: Int64((p.y - at.y).rounded()))
                send(e); at = p; await nap(ms)
            }
            let far = max(1, hypot(b.x - a.x, b.y - a.y)), ux = (b.x - a.x) / far, uy = (b.y - a.y) / far
            // Small steps first: a drag only counts as one after a few pixels.
            for d in [2.0, 4, 7, 11] where d < far { await move(CGPoint(x: a.x + ux * d, y: a.y + uy * d), 14) }
            let n = max(10, min(60, Int(far / 12)))
            for i in 1...n {
                if !live() { break }
                let k = Double(i) / Double(n), ease = k < 0.5 ? 2 * k * k : 1 - pow(-2 * k + 2, 2) / 2, d = max(11, far * ease)
                if d < far { await move(CGPoint(x: a.x + ux * d, y: a.y + uy * d), 9) }
            }
            // Rest on the target, with a nudge so that it notices.
            if live() { await move(b, 60); await move(CGPoint(x: b.x + 1, y: b.y), 40); await move(b, 160) }
            // Always release, even when interrupted.
            send(mouse(.leftMouseUp, at, .left, wid, pid)); await nap(30)
        }
        if real { await borrowed(a, run) } else { await run() }
    }

    static func scroll(_ p: CGPoint, pid: pid_t, window: CGWindowID, dx: Int, dy: Int) async {
        let steps = 6, w = spot(p, pid: pid, fallback: window)
        for _ in 0..<steps {
            guard let e = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: Int32(dy / steps), wheel2: Int32(dx / steps), wheel3: 0) else { return }
            aim(e, p, w, pid); if !mods.isEmpty { e.flags = mods }
            e.postToPid(pid)
            await nap(10)
        }
    }

    static let keyCodes: [String: Int] = [
        "return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab, "space": kVK_Space, "delete": kVK_Delete, "backspace": kVK_Delete,
        "forwarddelete": kVK_ForwardDelete, "esc": kVK_Escape, "escape": kVK_Escape, "left": kVK_LeftArrow, "right": kVK_RightArrow,
        "up": kVK_UpArrow, "down": kVK_DownArrow, "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f11": kVK_F11,
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33,
        "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
    ]
    struct Chord { let key: String; let code: CGKeyCode; let flags: CGEventFlags }
    static func chord(_ s: String) -> Chord? {
        var parts = s.lowercased().split(separator: "+", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let k = parts.popLast(), let c = keyCodes[k] else { return nil }
        var f: CGEventFlags = []
        for m in parts {
            switch m {
            case "cmd", "command", "⌘": f.insert(.maskCommand)
            case "shift", "⇧": f.insert(.maskShift)
            case "opt", "option", "alt", "⌥": f.insert(.maskAlternate)
            case "ctrl", "control", "⌃": f.insert(.maskControl)
            default: return nil
            }
        }
        return Chord(key: k, code: CGKeyCode(c), flags: f)
    }
    /// Who hears the keys. The system's own windows for saving and opening are drawn by another process: it has a window of its own in the very
    /// same place, never shown, and keys that go to the app instead are lost.
    static func hears(_ pid: pid_t) -> pid_t {
        if let h = heard.withLock({ $0 }), h.pid == pid, nowMs() - h.at < 200 { return h.to }
        let to = drawer(pid); heard.withLock { $0 = (pid, to, nowMs()) }; return to
    }
    private static let heard = OSAllocatedUnfairLock<(pid: pid_t, to: pid_t, at: Double)?>(initialState: nil)
    private static func drawer(_ pid: pid_t) -> pid_t {
        guard let w = AX.elem(AX.app(pid), kAXFocusedWindowAttribute).map(AX.windowID), w != 0, let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]],
              let own = l.first(where: { ($0[kCGWindowNumber as String] as? CGWindowID) == w }), let at = own[kCGWindowBounds as String] as? NSDictionary else { return pid }
        for x in l { guard let p = x[kCGWindowOwnerPID as String] as? pid_t, p != pid, x[kCGWindowIsOnscreen as String] as? Bool != true, x[kCGWindowBounds as String] as? NSDictionary == at, x[kCGWindowLayer as String] as? Int == own[kCGWindowLayer as String] as? Int else { continue }
            var b = [CChar](repeating: 0, count: 4096); if proc_pidpath(p, &b, 4096) > 0, String(cString: b).contains(".xpc/") { return p } }
        return pid
    }
    static func key(_ c: Chord, pid: pid_t, holdMs: Int = 14) async {
        guard allowed else { return }
        let pid = hears(pid); post(c, true, pid)
        var left = holdMs; while left > 0, allowed { await nap(min(20, left)); left -= 20 }
        post(c, false, pid); await nap(10)
    }
    private static func post(_ c: Chord, _ down: Bool, _ pid: pid_t) {
        guard let e = CGEvent(keyboardEventSource: src, virtualKey: c.code, keyDown: down) else { return }
        e.flags = c.flags.union(mods)
        e.postToPid(pid)
    }
    /// Modifier keys held down while something else is done, as in a click with Command.
    @TaskLocal static var mods: CGEventFlags = []
    private static let modKeys: [(CGEventFlags, Int)] = [(.maskCommand, kVK_Command), (.maskShift, kVK_Shift), (.maskAlternate, kVK_Option), (.maskControl, kVK_Control)]
    static func flags(_ s: String) -> CGEventFlags? { chord(s + "+a")?.flags }
    static func holding(_ f: CGEventFlags, pid: pid_t, _ work: () async -> Void) async {
        var on: CGEventFlags = []
        for (m, k) in modKeys where f.contains(m) { on.insert(m); let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(k), keyDown: true); e?.flags = on; e?.postToPid(pid) }
        await nap(14); await $mods.withValue(f) { await work() }; await nap(14)
        for (m, k) in modKeys.reversed() where f.contains(m) { on.remove(m); let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(k), keyDown: false); e?.flags = on; e?.postToPid(pid) }
    }
    /// Keys and the button pressed and not yet let go. Whatever happens, all are let go when the task ends.
    private static var heldKeys: [(name: String, pid: pid_t)] = [], heldAt: (p: CGPoint, w: CGWindowID, pid: pid_t)?
    static var held: [String] { heldKeys.map(\.name) + (heldAt == nil ? [] : ["鼠标"]) }
    private static func bare(_ n: String) -> Int? { ["shift": kVK_Shift, "cmd": kVK_Command, "command": kVK_Command, "opt": kVK_Option, "option": kVK_Option, "alt": kVK_Option, "ctrl": kVK_Control, "control": kVK_Control][n] ?? keyCodes[n] }
    static func known(_ n: String) -> Bool { bare(n.lowercased()) != nil }
    static func press(_ n: String, _ down: Bool, pid: pid_t) {
        let n = n.lowercased(); guard let k = bare(n), !down || allowed, let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(k), keyDown: down) else { return }
        heldKeys.removeAll { $0.name == n && $0.pid == pid }; if down { heldKeys.append((n, pid)) }
        var f: CGEventFlags = []; for h in heldKeys where h.pid == pid { if let m = flags(h.name) { f.formUnion(m) } }
        e.flags = f; e.postToPid(pid)
    }
    /// Several keys down together, as in running and jumping.
    static func together(_ ns: [String], ms: Int, pid: pid_t) async {
        for n in ns { press(n, true, pid: pid); await nap(8) }
        var left = ms; while left > 0, allowed { await nap(min(20, left)); left -= 20 }
        for n in ns.reversed() { press(n, false, pid: pid) }
    }
    static func releaseAll() {
        for h in heldKeys.reversed() { press(h.name, false, pid: h.pid) }; heldKeys = []
        if let h = heldAt { heldAt = nil; mouse(.leftMouseUp, h.p, .left, spot(h.p, pid: h.pid, fallback: h.w), h.pid)?.postToPid(h.pid) }
    }
    static func grab(_ p: CGPoint, pid: pid_t, window: CGWindowID) async {
        await focusQuietly(pid, window); guard allowed, heldAt == nil else { return }
        let w = spot(p, pid: pid, fallback: window); mouse(.mouseMoved, p, .left, w, pid, clicks: 0)?.postToPid(pid); await nap(12)
        mouse(.leftMouseDown, p, .left, w, pid)?.postToPid(pid); heldAt = (p, window, pid)
    }
    static func letGo(_ p: CGPoint?) async {
        guard let h = heldAt else { return }
        if let p, hypot(p.x - h.p.x, p.y - h.p.y) > 1 { await hover(p, ms: 30, pid: h.pid, window: h.w) }
        let q = p ?? heldAt?.p ?? h.p; heldAt = nil; mouse(.leftMouseUp, q, .left, spot(q, pid: h.pid, fallback: h.w), h.pid)?.postToPid(h.pid)
    }
    /// Moves over something and stays there, for menus and tips that open on their own. With the button held it drags.
    static func hover(_ p: CGPoint, ms: Int, pid: pid_t, window: CGWindowID) async {
        await focusQuietly(pid, window); let w = spot(p, pid: pid, fallback: window), from = heldAt?.p ?? CGPoint(x: p.x - 26, y: p.y - 18), t: CGEventType = heldAt == nil ? .mouseMoved : .leftMouseDragged
        let n = max(4, min(40, Int(hypot(p.x - from.x, p.y - from.y) / 14)))
        for i in 1...n { guard allowed else { return }; let k = Double(i) / Double(n); mouse(t, CGPoint(x: from.x + (p.x - from.x) * k, y: from.y + (p.y - from.y) * k), .left, w, pid, clicks: heldAt == nil ? 0 : 1)?.postToPid(pid); await nap(7) }
        if heldAt != nil { heldAt?.p = p }
        // A resting hand is never quite still, and says so: the person's own pointer passing by does not end the hover.
        var left = ms, k = 0
        while left > 0, allowed { await nap(min(40, left)); left -= 40; k += 1; if heldAt == nil { mouse(.mouseMoved, CGPoint(x: p.x + (k % 2 == 0 ? 0 : 0.6), y: p.y), .left, w, pid, clicks: 0)?.postToPid(pid) } }
    }
    /// Any button, any number of times, for as long as wanted.
    static func tap(_ p: CGPoint, button: Int, count: Int, ms: Int, pid: pid_t, window: CGWindowID) async {
        await focusQuietly(pid, window); guard allowed else { return }
        let w = spot(p, pid: pid, fallback: window), b: CGMouseButton = [.left, .right, .center][button]
        let d: CGEventType = [.leftMouseDown, .rightMouseDown, .otherMouseDown][button], u: CGEventType = [.leftMouseUp, .rightMouseUp, .otherMouseUp][button]
        mouse(.mouseMoved, p, .left, w, pid, clicks: 0)?.postToPid(pid); await nap(12)
        for i in 1...max(1, count) {
            guard allowed else { return }
            mouse(d, p, b, w, pid, clicks: i)?.postToPid(pid)
            var left = max(24, ms); while left > 0, allowed { await nap(min(24, left)); left -= 24 }
            mouse(u, p, b, w, pid, clicks: i)?.postToPid(pid); if i < count { await nap(45) }
        }
    }
    static func text(_ s: String, pid: pid_t, live: @escaping () -> Bool) async {
        let to = hears(pid)
        for ch in s {
            if !live() { return }
            if ch == "\n" { if let c = chord("return") { await key(c, pid: pid) }; continue }
            var u = Array(String(ch).utf16)
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { return }
                e.flags = []
                e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u)
                e.postToPid(to)
            }
            await nap(6)
        }
    }
}
