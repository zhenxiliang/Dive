import AppKit
import os
import CoreImage
import ScreenCaptureKit
import UniformTypeIdentifiers

struct Shot { let jpeg: Data; let crop: CGRect; let size: CGSize; var look: Reflex.Small?; var at = 0.0 }

/// What is being worked on: a window and everything the app has put on it, front to back. Sheets, popovers, small panels, lists and menus are
/// windows of their own to the system. The picture, the numbered list, clicks and keys all go by this one answer.
enum Ensemble {
    struct Pane { let id: CGWindowID, frame: CGRect, layer: Int }
    private typealias Con = @convention(c) () -> Int32
    private typealias Kin = @convention(c) (Int32, CGWindowID) -> Unmanaged<CFArray>?
    private static func sky<T>(_ n: String, _: T.Type) -> T? { dlsym(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY), n).map { unsafeBitCast($0, to: T.self) } }
    private static let con = sky("SLSMainConnectionID", Con.self)?() ?? 0, kin = sky("SLSCopyAssociatedWindows", Kin.self)
    private typealias Tags = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<UInt64>, Int32) -> Int32
    private static let tags = sky("SLSGetWindowTags", Tags.self)
    /// Lies over the rest for show only: the app has told the system that the mouse goes through it.
    static func airy(_ w: CGWindowID) -> Bool { flag(w, 9) }
    /// Takes the real keyboard as soon as it is pressed into, although its app stays behind: small panels that float over the work of others.
    static func grabs(_ w: CGWindowID) -> Bool { flag(w, 16) }
    private static func flag(_ w: CGWindowID, _ bit: UInt64) -> Bool { var t: UInt64 = 0; return w != 0 && tags?(con, w, &t, 64) == 0 && t & 1 << bit != 0 }
    /// The windows the app has fastened together with this one, whatever they are.
    static func hung(_ w: CGWindowID) -> Set<CGWindowID> { Set((kin?(con, w)?.takeRetainedValue() as? [NSNumber] ?? []).map(\.uint32Value) + [w]) }
    /// The parts of an app's windows that the system draws for it in another process, as of the last look. That process has a window of its own in the very
    /// same place, never shown, and what is meant for such a part has to be sent there.
    struct Guest { let by: pid_t, id: CGWindowID, frame: CGRect }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var guests: [pid_t: [Guest]] = [:], bare: [pid_t: Double] = [:]
    static func guest(_ pid: pid_t, at p: CGPoint, in f: CGRect) -> Guest? { lock.withLock { guests[pid]?.first { $0.frame.contains(p) && f.insetBy(dx: -2, dy: -2).contains($0.frame) } } }
    static func note(_ pid: pid_t, _ parts: [pid_t: CGRect]) {
        let new = parts.compactMap { q, r in windows(of: q).filter { $0.frame.insetBy(dx: -2, dy: -2).contains(r) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }.map { Guest(by: q, id: $0.id, frame: $0.frame) } }
        lock.withLock { guests[pid] = new }
    }
    /// All windows of a process, shown or not. Those that draw web pages have none; that is remembered for a while.
    static func windows(of q: pid_t) -> [Pane] {
        if let t = lock.withLock({ bare[q] }), nowMs() - t < 3000 { return [] }
        let l = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w -> Pane? in
            guard w[kCGWindowOwnerPID as String] as? pid_t == q, let id = w[kCGWindowNumber as String] as? CGWindowID, let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { return nil }
            return Pane(id: id, frame: f, layer: (w[kCGWindowLayer as String] as? Int) ?? 0)
        }
        lock.withLock { bare[q] = l.isEmpty ? nowMs() : nil }
        return l
    }
    /// Every window the app has on the screen now, but for specks.
    static func ids(_ pid: pid_t) -> Set<CGWindowID> {
        Set((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            w[kCGWindowOwnerPID as String] as? pid_t == pid && (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }.map { $0.width > 20 && $0.height > 20 } == true ? w[kCGWindowNumber as String] as? CGWindowID : nil })
    }
    static func owner(_ w: CGWindowID) -> pid_t? {
        ((CGWindowListCreateDescriptionFromArray([UnsafeRawPointer(bitPattern: UInt(w))].withUnsafeBufferPointer { CFArrayCreate(nil, UnsafeMutablePointer(mutating: $0.baseAddress!), 1, nil) }) as? [[String: Any]])?.first)?[kCGWindowOwnerPID as String] as? pid_t
    }
    /// The window in hand. `lay`: what already lay about when it was taken; `seen`: what there was at the last look; `brought`: what has come up, or come
    /// to have the keys, through something that was done here.
    private struct Hand { var window: CGWindowID, asked: Bool, lay: Set<CGWindowID>, seen: Set<CGWindowID>, brought: Set<CGWindowID> = [], last: Set<CGWindowID>, ears: CGWindowID }
    nonisolated(unsafe) private static var hand: [pid_t: Hand] = [:]
    static func drop() { lock.withLock { hand = [:] } }
    static func look(_ pid: pid_t, _ window: CGWindowID, asked: Bool) {
        let now = ids(pid), e = AX.ears(pid)
        lock.withLock { var h = hand[pid].flatMap { $0.window == window && $0.asked == asked ? $0 : nil } ?? Hand(window: window, asked: asked, lay: now, seen: now, last: now, ears: e); h.seen = now; h.last = now; h.ears = e; hand[pid] = h }
    }
    /// Before and after each thing that is done. `mine`: what is new comes of it. What an app opens by itself is nobody's doing, and gets nothing that was meant for
    /// the window in hand until it has been looked at.
    static func notice(_ pid: pid_t, mine: Bool) {
        let now = ids(pid), e = AX.ears(pid)
        lock.withLock { guard var h = hand[pid] else { return }; if mine { h.brought.formUnion(now.subtracting(h.last)); if e != h.ears { h.brought.insert(e) } }; h.last = now; h.ears = e; hand[pid] = h }
    }
    /// Whether keys may go to a window while another is in hand.
    static func invited(_ pid: pid_t, _ w: CGWindowID, _ window: CGWindowID) -> Bool {
        let l = set(pid, window, alone: true).panes; return l.isEmpty || l.contains { $0.id == w } || lock.withLock { hand[pid] }.map { $0.window != window || $0.brought.contains(w) } ?? true
    }
    /// What lies over a window belongs to it, and so does what stands by it and was brought up here, or has come up since it was taken and been looked at. `apart`: neither shown nor touched. That is what already lay over a window
    /// that was asked for by name, and what has come up by itself since the last look. `alone`: only what is fastened to it or floats.
    static func set(_ pid: pid_t, _ window: CGWindowID, alone: Bool = false) -> (panes: [Pane], apart: Set<CGWindowID>) {
        guard window != 0, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return ([], []) }
        let all = list.compactMap { w -> Pane? in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, let id = w[kCGWindowNumber as String] as? CGWindowID, let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b),
                  id == window || f.width > 20 && f.height > 20 && ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05 else { return nil }
            return Pane(id: id, frame: f, layer: (w[kCGWindowLayer as String] as? Int) ?? 0)
        }
        guard let at = all.firstIndex(where: { $0.id == window }) else { return ([], []) }
        let mine = hung(window), own = all[at].frame, near = own.insetBy(dx: -80, dy: -80), h = lock.withLock { hand[pid] }.flatMap { $0.window == window ? $0 : nil }
        let loose = all.filter { !mine.contains($0.id) && $0.layer == 0 }.map(\.id), over = alone ? [] : Set(all[..<at].filter { loose.contains($0.id) && $0.frame.intersects(own) }.map(\.id))
        let came = h.map { $0.seen.subtracting($0.lay).union($0.brought) } ?? [], apart = Set(loose.filter { id in h.map { !$0.brought.contains(id) && (!$0.seen.contains(id) || $0.asked && over.contains(id) && $0.lay.contains(id)) } ?? false }.flatMap(hung))
        return (all.filter { p in mine.contains(p.id) || !apart.contains(p.id) && (over.contains(p.id) || (p.layer > 0 ? p.frame.width * p.frame.height < 1_200_000 : !alone && came.contains(p.id)) && p.frame.intersects(near)) }, apart)
    }
    /// Windows of the app that are not in the picture although they might be looked for there: set aside, or brought up too far away.
    static func missing(_ pid: pid_t, _ window: CGWindowID) -> Set<CGWindowID> {
        let s = set(pid, window); return s.apart.union(lock.withLock { hand[pid] }.flatMap { $0.window == window ? $0.brought.intersection(ids(pid)).subtracting(s.panes.map(\.id)) : nil } ?? [])
    }
    /// The menu that is open in the app, the innermost one: a window on the level of menus that the app itself does not count among its windows.
    static func menu(_ pid: pid_t) -> AXUIElement? {
        let l = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w -> Pane? in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, let n = w[kCGWindowLayer as String] as? Int, n >= Int(CGWindowLevelForKey(.popUpMenuWindow)), let id = w[kCGWindowNumber as String] as? CGWindowID, let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { return nil }
            return Pane(id: id, frame: f, layer: n)
        }
        if l.isEmpty { return nil }
        let a = AX.app(pid)
        // Entries do not say which window they are in, only what lies at a place does.
        for f in l.map(\.frame) { for y in [0.5, 0.2, 0.8] {
            var e: AXUIElement?; guard AXUIElementCopyElementAtPosition(a, Float(f.midX), Float(f.minY + f.height * y), &e) == .success, var at = e else { continue }
            for _ in 0..<4 { if AX.str(at, kAXRoleAttribute) == kAXMenuRole { return at }; guard let up = AX.elem(at, kAXParentAttribute) else { break }; at = up }
        } }
        return AX.elems(a, kAXChildrenAttribute).first { AX.str($0, kAXRoleAttribute) == kAXMenuRole }
    }
    /// The same thing as accessibility knows it: one of the app's windows, or what is found at a place where nothing else of the app lies over it.
    static func root(_ p: Pane, _ panes: [Pane], _ windows: [AXUIElement], _ app: AXUIElement) -> AXUIElement? {
        if let w = windows.first(where: { AX.windowID($0) == p.id }) { return w }
        let over = panes.prefix { $0.id != p.id }; var steps = 0
        for (x, y) in [(0.5, 0.5), (0.5, 0.15), (0.5, 0.85), (0.15, 0.5), (0.85, 0.5)] {
            let q = CGPoint(x: p.frame.minX + p.frame.width * x, y: p.frame.minY + p.frame.height * y); var e: AXUIElement?
            guard !over.contains(where: { $0.frame.contains(q) }), AXUIElementCopyElementAtPosition(app, Float(q.x), Float(q.y), &e) == .success, var at = e else { continue }
            // What is drawn for the app by the system names a window of its own; the one it is shown in lies further up.
            var top = AX.windowID(at) == p.id ? at : nil
            while steps < 60, let up = AX.elem(at, kAXParentAttribute), case let w = AX.windowID(up), w == p.id || top == nil && !panes.contains(where: { $0.id == w }) { steps += 1; at = up; if w == p.id { top = up } }
            if let top { return top }
        }
        return nil
    }
}

/// Keeps a change-gated live view of the target app's window, so the newest frame is
/// already in memory when a decision is needed. Other apps are blacked out by the filter.
final class LiveView: NSObject, SCStreamOutput, SCStreamDelegate {
    private let q = DispatchQueue(label: "dive.capture", qos: .userInteractive)
    private let lock = NSLock()
    private var stream: SCStream?
    private var buffer: CVPixelBuffer?
    private var bufferCrop: CGRect = .zero
    private var pid: pid_t = 0
    private var crop: CGRect = .zero
    private var generation = 0
    private var solo: CGWindowID = 0, apart: Set<CGWindowID> = []
    private(set) var lastChange = 0.0
    private(set) var frames = 0
    private static let ci = CIContext(options: [.cacheIntermediates: false])

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Measured: at 1.2 megapixels it points more accurately than at full size (56 of 60 against 41), and answers sooner.
    static let maxPixels = 1_200_000.0
    static func outSize(_ r: CGRect) -> CGSize {
        let k = min(2.0, (maxPixels / Double(max(1, r.width * r.height))).squareRoot())
        // Exactly 1000 high, slightly stretched if need be. DeepSeek is asked for 0–1000 but now and then writes a height in pixels;
        // at 888 high that is off by a ninth, at 1000 the two are the same number. Measured: 14 of 20 off by more than 20 pixels before, none after.
        return CGSize(width: max(2, (r.width * k).rounded()), height: r.height <= 1400 && r.height > 40 ? 1000 : max(2, (r.height * k).rounded()))
    }

    /// Window frame plus whatever the app has put on it right now.
    static func crop(window: CGRect, panes: [Ensemble.Pane], full: Bool = false) -> CGRect {
        if full, let d = displays().first(where: { $0.contains(CGPoint(x: window.midX, y: window.midY)) }) { return d }
        var r = panes.reduce(window) { $0.union($1.frame) }
        for d in displays() where d.intersects(window) && d.contains(CGPoint(x: window.midX, y: window.midY)) { r = r.intersection(d) }
        return r.integral
    }
    /// Whether one picture can hold both.
    static func together(_ a: CGRect, _ b: CGRect) -> Bool { displays().contains { $0.contains(CGPoint(x: a.midX, y: a.midY)) && $0.contains(CGPoint(x: b.midX, y: b.midY)) } }
    static func displays() -> [CGRect] {
        var n: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &n)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(n))
        CGGetActiveDisplayList(n, &ids, &n)
        return ids.map { CGDisplayBounds($0) }
    }

    /// False when the window sits on another Space or is fully hidden, where a display capture would come out black.
    static func visible(_ id: CGWindowID) -> Bool {
        guard id != 0 else { return true }
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return l.contains { ($0[kCGWindowNumber as String] as? CGWindowID) == id }
    }
    /// Some apps, WeChat among them, forbid capture of their windows. That is respected, not worked around.
    static func shareable(_ id: CGWindowID) -> Bool {
        guard id != 0 else { return true }
        let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return l.first { ($0[kCGWindowNumber as String] as? CGWindowID) == id }.map { ($0[kCGWindowSharingState as String] as? Int) != 0 } ?? true
    }
    /// True when other windows hide every part of this one. Apps stop drawing then, so animation and games stall.
    static func covered(_ id: CGWindowID) -> Bool {
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var above: [CGRect] = []
        for w in l {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { continue }
            if (w[kCGWindowNumber as String] as? CGWindowID) == id {
                let on = displays()
                for i in 1..<14 { for j in 1..<14 {
                    let p = CGPoint(x: f.minX + f.width * Double(i) / 14, y: f.minY + f.height * Double(j) / 14)
                    if on.contains(where: { $0.contains(p) }) && !above.contains(where: { $0.contains(p) }) { return false }
                } }
                return true
            }
            if (w[kCGWindowOwnerPID as String] as? pid_t) != getpid(), ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.95, ((w[kCGWindowLayer as String] as? Int) ?? 0) == 0 { above.append(f) }
        }
        return false
    }
    /// How much of a window can be seen, from 0 to 1.
    static func shown(_ id: CGWindowID) -> Double {
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var above: [CGRect] = []
        for w in l {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { continue }
            if (w[kCGWindowNumber as String] as? CGWindowID) == id {
                var n = 0
                for i in 1..<14 { for j in 1..<14 { let p = CGPoint(x: f.minX + f.width * Double(i) / 14, y: f.minY + f.height * Double(j) / 14); if !above.contains(where: { $0.contains(p) }) { n += 1 } } }
                return Double(n) / 169
            }
            if (w[kCGWindowOwnerPID as String] as? pid_t) != getpid(), ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.95, ((w[kCGWindowLayer as String] as? Int) ?? 0) == 0 { above.append(f) }
        }
        return 0
    }
    #if DEV
    /// Tests: as if the window were hidden behind others.
    nonisolated(unsafe) static var alone = false
    #endif
    static func area(pid: pid_t, window w: AXUIElement) -> (crop: CGRect, solo: CGWindowID, apart: Set<CGWindowID>) {
        let id = AX.windowID(w), f = AX.rect(w)
        #if DEV
        if alone { return (f, id, []) }
        #endif
        if !visible(id) { return (f, id, []) }
        let s = Ensemble.set(pid, id)
        return (crop(window: f, panes: s.panes, full: AX.bool(w, "AXFullScreen")), 0, s.apart)
    }

    /// `solo` captures that one window wherever it is; 0 captures the app's part of the display.
    /// `apart`: windows of the app that are left out of it.
    func follow(pid: pid_t, _ a: (crop: CGRect, solo: CGWindowID, apart: Set<CGWindowID>)) async {
        guard await Self.within(4000, { await self.begin(pid, a); return true }) == nil else { return }
        // The next look starts afresh.
        Trace.shared.log("capture_silent"); lock.withLock { generation += 1; stream = nil; buffer = nil; strip = []; self.pid = 0 }
    }
    /// Asks for something that the system may never answer, and goes on without it after so long.
    private static func within<T: Sendable>(_ ms: Int, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withCheckedContinuation { c in
            let over = OSAllocatedUnfairLock(initialState: false)
            let end: @Sendable (T?) -> Void = { v in if over.withLock({ d -> Bool in defer { d = true }; return !d }) { c.resume(returning: v) } }
            Task.detached { end(await work()) }
            Task.detached { try? await Task.sleep(for: .milliseconds(ms)); end(nil) }
        }
    }
    private func begin(_ pid: pid_t, _ a: (crop: CGRect, solo: CGWindowID, apart: Set<CGWindowID>)) async {
        let (crop, solo, apart) = a
        guard Self.allowed, crop.width > 40, crop.height > 40 else { return }
        let (same, close, gen): (Bool, Bool, Int) = lock.withLock {
            let s = self.pid == pid && self.solo == solo && stream != nil
            let c = s && self.apart == apart && abs(self.crop.minX - crop.minX) < 1 && abs(self.crop.minY - crop.minY) < 1 && abs(self.crop.width - crop.width) < 1 && abs(self.crop.height - crop.height) < 1
            if !c { generation += 1 }
            return (s, c, generation)
        }
        if close { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: solo == 0)
            if solo != 0 {
                guard let w = content.windows.first(where: { $0.windowID == solo }) else { return }
                await stop()
                // A single window always keeps its proportions. In a picture of other proportions that leaves a black strip, and everything
                // further down is taken for lying lower than it does. So it is taken as it is, and stretched when it is looked at.
                let c = Self.config(crop, crop); c.sourceRect = .zero; c.includeChildWindows = false
                let k = min(CGFloat(c.width) / crop.width, CGFloat(c.height) / crop.height); c.width = max(2, Int((crop.width * k).rounded())); c.height = max(2, Int((crop.height * k).rounded()))
                let st = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: self)
                try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
                lock.withLock { self.stream = st; self.pid = pid; self.crop = crop; self.solo = solo; self.apart = []; buffer = nil; strip = [] }
                try await st.startCapture()
                return
            }
            let mid = CGPoint(x: crop.midX, y: crop.midY)
            guard let display = content.displays.first(where: { $0.frame.contains(mid) }) ?? content.displays.first,
                  let app = content.applications.first(where: { $0.processID == pid }) else { return }
            let cfg = Self.config(crop, display.frame)
            if same, let st = lock.withLock({ stream }), display.frame.contains(CGPoint(x: self.crop.midX, y: self.crop.midY)) {
                // The stream goes on; only what it shows changes.
                if lock.withLock({ self.apart != apart }) { try await st.updateContentFilter(SCContentFilter(display: display, including: [app], exceptingWindows: Self.out(content, apart))) }
                try await st.updateConfiguration(cfg)
                lock.withLock { if gen == generation { self.crop = crop; self.apart = apart; buffer = nil; strip = [] } }
                return
            }
            guard lock.withLock({ gen == generation }) else { return }
            await stop()
            let st = SCStream(filter: SCContentFilter(display: display, including: [app], exceptingWindows: Self.out(content, apart)), configuration: cfg, delegate: self)
            try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
            lock.withLock { self.stream = st; self.pid = pid; self.crop = crop; self.solo = 0; self.apart = apart; buffer = nil; strip = [] }
            try await st.startCapture()
        } catch {
            Trace.shared.log("capture_error", ["e": "\(error.localizedDescription)"])
            // A newer request may already have put its own stream in place.
            lock.withLock { if gen == generation { stream = nil } }
        }
    }
    private static func config(_ crop: CGRect, _ display: CGRect) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        let z = outSize(crop)
        c.sourceRect = CGRect(x: crop.minX - display.minX, y: crop.minY - display.minY, width: crop.width, height: crop.height)
        c.width = Int(z.width); c.height = Int(z.height); c.scalesToFit = true; c.preservesAspectRatio = false
        c.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        c.queueDepth = 4
        c.showsCursor = false
        c.pixelFormat = kCVPixelFormatType_32BGRA
        return c
    }
    private var bufferAt = 0.0
    /// The last second or so, small and with its times: where something came from is already known when the model answers.
    struct Glimpse { let at: Double, look: Reflex.Small, crop: CGRect }
    private var strip: [Glimpse] = []
    func recent() -> [Glimpse] { lock.withLock { strip } }
    /// The newest frame and when it came in.
    func latest() -> (CVPixelBuffer, CGRect, Double)? { lock.withLock { buffer.map { ($0, bufferCrop, bufferAt) } } }
    var running: Bool { lock.withLock { stream != nil } }
    func stop() async {
        let st = lock.withLock { () -> SCStream? in let s = stream; stream = nil; buffer = nil; strip = []; pid = 0; return s }
        try? await st?.stopCapture()
    }
    func stream(_ s: SCStream, didStopWithError error: Error) { lock.withLock { if s === stream { stream = nil; buffer = nil; strip = []; pid = 0 } } }

    func stream(_ s: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pb = sb.imageBuffer,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        let came = nowMs(), now = Self.probe(pb), look = Reflex.small(pb)
        lock.withLock {
            guard s === stream else { return }
            // Frames also arrive when nothing visible moved, so compare pixels. A blinking caret touches one or two samples.
            var n = 0
            let t = Float(nowMs() - self.born)
            if now.count == samples.count {
                // A spot that has kept changing for a while is a video or a spinner. Waiting for it would never end.
                for i in now.indices where abs(Int(now[i]) - Int(samples[i])) > 18 {
                    if t - hot[i].last > 220 { hot[i].since = t }
                    hot[i].last = t
                    if t - hot[i].since > 700 { samples[i] = now[i] } else { n += 1 }
                }
            } else { n = 99; hot = Array(repeating: (since: -1e6, last: -1e6), count: now.count) }
            buffer = pb; bufferCrop = crop; bufferAt = came; frames += 1
            if let look {
                if let l = strip.last, l.crop != crop || l.look.w != look.w || l.look.h != look.h { strip = [] }
                strip.append(Glimpse(at: came, look: look, crop: crop))
                strip.removeAll { came - $0.at > 1200 }; if strip.count > 40 { strip.removeFirst(strip.count - 40) }
            }
            if n > 2 { lastChange = nowMs(); samples = now }
        }
    }
    private var samples: [UInt8] = []
    private var hot: [(since: Float, last: Float)] = []
    private let born = nowMs()
    /// Green channel on a sparse grid, about 16k points.
    private static func probe(_ pb: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRow(pb)
        let sx = max(1, w / 160), sy = max(1, h / 100)
        var out = [UInt8](); out.reserveCapacity(17_000)
        for y in stride(from: sy / 2, to: h, by: sy) { let p = base + y * row; for x in stride(from: (y / sy % 2) * sx / 2, to: w, by: sx) { out.append(p[x * 4 + 1]) } }
        return out
    }

    /// Newest frame, encoded. Falls back to a one-shot capture when the stream has nothing yet.
    func shot(pid: pid_t, crop: CGRect) async -> Shot? {
        guard Self.allowed else { return nil }
        for _ in 0..<12 {
            let hit = lock.withLock { () -> (CVPixelBuffer, CGRect, Double)? in
                guard self.pid == pid, let b = buffer, abs(bufferCrop.width - crop.width) < 2, abs(bufferCrop.minX - crop.minX) < 2, abs(bufferCrop.minY - crop.minY) < 2 else { return nil }
                return (b, bufferCrop, bufferAt)
            }
            if let (b, c, t) = hit {
                let own = CGSize(width: CVPixelBufferGetWidth(b), height: CVPixelBufferGetHeight(b)), want = Self.outSize(c), odd = abs(own.height - want.height) > 2 || abs(own.width - want.width) > 2
                var i = CIImage(cvPixelBuffer: b); if odd { i = i.transformed(by: CGAffineTransform(scaleX: want.width / own.width, y: want.height / own.height)) }
                guard let j = Self.jpeg(i) else { continue }
                return Shot(jpeg: j, crop: c, size: odd ? want : own, look: Reflex.small(b), at: t)
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return lock.withLock({ solo }) != 0 ? nil : await Self.within(4000) { [apart = lock.withLock { apart }] in await Self.once(pid: pid, crop: crop, apart: apart) }
    }
    private static func out(_ c: SCShareableContent, _ apart: Set<CGWindowID>) -> [SCWindow] { c.windows.filter { apart.contains($0.windowID) } }
    static func once(pid: pid_t, crop: CGRect, apart: Set<CGWindowID> = []) async -> Shot? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: crop.midX, y: crop.midY)) }),
              let app = content.applications.first(where: { $0.processID == pid }) else { return nil }
        let f = SCContentFilter(display: display, including: [app], exceptingWindows: out(content, apart))
        guard let img = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: config(crop, display.frame)), let j = jpeg(CIImage(cgImage: img)) else { return nil }
        return Shot(jpeg: j, crop: crop, size: CGSize(width: img.width, height: img.height))
    }
    /// Whole display without Dive itself or apps switched off.
    static func desktop(containing p: CGPoint) async -> Shot? {
        guard allowed, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.frame.contains(p) }) ?? content.displays.first else { return nil }
        let hidden = content.applications.filter { a in
            a.processID == getpid() || Prefs.isHidden(NSRunningApplication(processIdentifier: a.processID))
        }
        let f = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])
        guard let img = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: config(display.frame, display.frame)), let j = jpeg(CIImage(cgImage: img)) else { return nil }
        return Shot(jpeg: j, crop: display.frame, size: CGSize(width: img.width, height: img.height))
    }
    /// How much of a picture is one flat colour.
    static func blank(_ j: Data) -> Double {
        guard let s = CGImageSourceCreateWithData(j as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return 0 }
        let w = 160, h = 100; var px = [UInt8](repeating: 0, count: w * h)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        c.interpolationQuality = .none; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        var n = [Int](repeating: 0, count: 43); for v in px { n[Int(v) / 6] += 1 }
        return Double(n.max() ?? 0) / Double(px.count)
    }
    /// Part of a window at full sharpness. Works for the app's visible window; nil when it cannot be had.
    func closeup(pid: pid_t, area r: CGRect) async -> Data? {
        guard Self.allowed, r.width > 4, r.height > 4, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return nil }
        let id = lock.withLock { solo }, c = SCStreamConfiguration()
        c.showsCursor = false
        let f: SCContentFilter
        if id != 0, let w = content.windows.first(where: { $0.windowID == id }) {
            f = SCContentFilter(desktopIndependentWindow: w); c.sourceRect = CGRect(x: r.minX - w.frame.minX, y: r.minY - w.frame.minY, width: r.width, height: r.height)
        } else if let d = content.displays.first(where: { $0.frame.contains(CGPoint(x: r.midX, y: r.midY)) }), let app = content.applications.first(where: { $0.processID == pid }) {
            f = SCContentFilter(display: d, including: [app], exceptingWindows: Self.out(content, lock.withLock { apart })); c.sourceRect = CGRect(x: r.minX - d.frame.minX, y: r.minY - d.frame.minY, width: r.width, height: r.height)
        } else { return nil }
        // Every pixel the screen has, then enlarged so that the model gets enough to look at.
        let px = CGFloat(f.pointPixelScale)
        c.width = max(2, Int(r.width * px)); c.height = max(2, Int(r.height * px))
        guard let img = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: c) else { return nil }
        let k = min(5, max(1, 1100 / CGFloat(max(img.width, img.height))))
        let big = CIImage(cgImage: img).applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: 1])
        return Self.jpeg(big)
    }
    static func shrink(_ j: Data, to px: Double) -> Data {
        guard let i = CIImage(data: j) else { return j }
        let k = min(1, (px / Double(i.extent.width * i.extent.height)).squareRoot())
        return k > 0.995 ? j : jpeg(i.transformed(by: CGAffineTransform(scaleX: k, y: k))) ?? j
    }
    /// Another shape for the same picture: stretched, or with an empty band below and beside it.
    static func reshape(_ j: Data, to z: CGSize, pad: Bool) -> Data? {
        guard let i = CIImage(data: j) else { return nil }
        if pad { return jpeg(i.transformed(by: CGAffineTransform(translationX: 0, y: z.height - i.extent.height)).composited(over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: z)))) }
        return jpeg(i.transformed(by: CGAffineTransform(scaleX: z.width / i.extent.width, y: z.height / i.extent.height)).cropped(to: CGRect(origin: .zero, size: z)))
    }
    /// The newest raw frame, for local matching.
    func frame() -> (CVPixelBuffer, CGRect)? { lock.withLock { buffer.map { ($0, bufferCrop) } } }
    static func jpeg(_ i: CIImage) -> Data? {
        ci.jpegRepresentation(of: i, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.62])
    }

    /// Waits until the window has been still for `quiet` ms, or `cap` ms have passed. Returns whether anything moved.
    func settle(since: Double, quiet: Double, cap: Double) async -> Bool {
        let t0 = nowMs()
        while nowMs() - t0 < cap {
            let last = lock.withLock { lastChange }
            let moved = last > since
            if moved && nowMs() - last >= quiet { return true }
            if !moved && nowMs() - t0 >= quiet * 2.2 { return false }
            try? await Task.sleep(for: .milliseconds(12))
        }
        return lock.withLock { lastChange } > since
    }
}
