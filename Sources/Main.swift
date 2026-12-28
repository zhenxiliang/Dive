import AppKit
import AVFoundation
import Carbon.HIToolbox
#if DEV
import ScreenCaptureKit
#endif
import ServiceManagement
import SwiftUI

@main enum Entry {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--selftest") {
            let ok = SelfTest.run()
            var r: (Int, [String])?
            Task { r = await EarTest.run() }
            while r == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            r!.1.forEach { print($0) }
            print(r!.1.isEmpty ? "听话规则通过 \(r!.0) 项" : "听话规则失败 \(r!.1.count) / \(r!.0)")
            exit(ok && r!.1.isEmpty ? 0 : 1)
        }
        let app = NSApplication.shared
        let d = Delegate()
        app.delegate = d
        app.setActivationPolicy(Prefs.inDock ? .regular : .accessory)
        withExtendedLifetime(d) { app.run() }
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate, AgentUI, Hands {
    private var hud: HUD!
    private var overlay: Overlay!
    private(set) var ink: Ink!
    private var bubble: Bubble!
    let agent = Agent()
    let voice = Voice()
    private var settings: NSWindow?
    private var item: NSStatusItem!
    private var lastEsc = 0.0
    private var rest: Task<Void, Never>?, fade: Task<Void, Never>?
    private var warmed = false, hinted = false, spokeAt = -1e12
    private var quiet = (0, ""), spoken = 0
    private let aim = Aim()
    private lazy var ear = Ear(self, aim)
    private var control: Control?
    private var hotkey: EventHotKeyRef?
    private(set) var saidLog: [String] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        // Two copies would fight over the microphone and the bar. The person decides which one stays.
        if !Prefs.headless, let id = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != getpid() && !$0.isTerminated && kill($0.processIdentifier, 0) == 0 && !Self.isTest($0.processIdentifier) }
            if !others.isEmpty {
                let a = NSAlert()
                a.messageText = "Dive 已经在运行"
                a.informativeText = "要退出正在运行的那个，换成刚打开的这个（\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") 版）吗？"
                a.addButton(withTitle: "换成这个"); a.addButton(withTitle: "取消")
                NSApp.activate(ignoringOtherApps: true)
                guard a.runModal() == .alertFirstButtonReturn else { NSApp.terminate(nil); return }
                others.forEach { $0.terminate() }
                let t = nowMs()
                while nowMs() - t < 2500, others.contains(where: { kill($0.processIdentifier, 0) == 0 }) { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
                others.filter { kill($0.processIdentifier, 0) == 0 }.forEach { $0.forceTerminate() }
            }
        }
        hud = HUD(); overlay = Overlay(); bubble = Bubble(); ink = Ink()
        ink.changed = { [weak self] on in self?.hud.model.inked = on; Aim.drawn = on }; ink.still = { [weak self] t in guard let v = self?.agent.view, v.running else { return nil }; return v.lastChange <= t }; hud.model.wipe = { [weak self] in self?.ink.wipe(nil) }
        Input.watch()
        agent.ui = self
        let m = hud.model
        m.toggleMic = { [weak self] in self?.toggleMic() }
        m.send = { [weak self] in self?.type($0) }
        m.stop = { [weak self] in self?.ear.stopped(); self?.agent.stop() }
        m.settings = { [weak self] in self?.openSettings() }
        m.hearing = { [weak self] in self?.showSettings(.voice) }
        EarStore.shared.finished = { [weak self] in guard let self, !self.agent.busy else { return }; self.hud.model.status = self.hud.model.mic ? "千问装好了，接着说就行" : "千问装好了，听得更准" }
        voice.on = { [weak self] in self?.heard($0) }
        aim.voice = { [weak self] in self?.voice.speaker(since: $0) ?? .off }
        Task.detached(priority: .utility) { Voiceprint.shared.load() }
        Enroller.hush = { [weak self] in if self?.hud.model.mic == true { self?.toggleMic() } }
        aim.situation = { [weak self] in self?.agent.situation ?? "" }
        aim.late = { [weak self] in self?.ear.late($0) }
        agent.sinceSpoke = { [weak self] in nowMs() - (self?.spokeAt ?? -1e12) }
        agent.overheard = { [weak self] in self?.aim.overheard($0) ?? "" }
        m.insist = { [weak self] in guard let self, let s = self.hud.model.offer else { return }; self.hud.model.offer = nil; self.ear.late(s) }
        bubble.drawn = { [weak self] in self?.ink.covering ?? [] }; ink.added = { [weak self] in self?.bubble.makeWay() }
        if Prefs.headless { control = Control(self); control?.start(); Task.detached { _ = Apps.installed() }; return }
        // Another app, another desktop, another screen: the bar comes along, what was said about the last place does not.
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.bubble.left() }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { MainActor.assumeIsolated { self?.hud.follow() } }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { self?.hud.follow() } } }
        menu(); keys()
        Task.detached { _ = Apps.installed() }
        // Words added by hand used to stand among the built-in ones.
        let added = Prefs.words.filter { !Hearing.common.contains($0) }; if !added.isEmpty { Hotwords.add(added); Prefs.words.removeAll { added.contains($0) } }
        let new = Welcome.due && !Self.atLogin
        // Only the first time, and before anything new is written down.
        Ledger.shared.recall(days: Meter.days)
        EarStore.shared.provide(); Updates.shared.start()
        Task { _ = await Dictation.shared.here(Dictation.transcriber()); if new, Dictation.shared.missing { _ = await Dictation.shared.provide() } }
        let lacking = !Brain.shared.ready || !AXIsProcessTrusted() || !CGPreflightScreenCaptureAccess()
        // One thing after the other: first what is being fetched, then what is left to set up.
        if new { Prefs.earTold = true; openWelcome { [weak self] in if lacking { self?.openSettings() } } }
        if lacking { m.status = "先在设置里完成授权和密钥"; if !new { openSettings() } }
        else { Task { try? await Brain.shared.warm() }; arrive(asked: !Self.atLogin) }
        #if DEV
        if CommandLine.arguments.contains("--dev") { control = Control(self); control?.start() }
        #endif
    }
    private static func isTest(_ pid: pid_t) -> Bool {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], n = 0
        guard sysctl(&mib, 3, nil, &n, nil, 0) == 0, n > 0 else { return false }
        var buf = [UInt8](repeating: 0, count: n)
        guard sysctl(&mib, 3, &buf, &n, nil, 0) == 0 else { return false }
        return Data(buf).range(of: Data("--headless".utf8)) != nil
    }
    /// Started by the system at login, not by the person.
    private static var atLogin: Bool {
        guard let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == AEEventID(kAEOpenApplication) else { return false }
        return e.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
    /// The icon was clicked: show the bar, start listening, and give the screen back to what the person was working in.
    private func arrive(asked: Bool) {
        hud.show()
        if asked, Prefs.listenOnOpen, !hud.model.mic, AVCaptureDevice.authorizationStatus(for: .audio) != .denied { toggleMic() }
        guard settings?.isVisible != true, welcome?.isVisible != true, NSApp.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid(), let b = Apps.behind() else { return }
        NSApp.yieldActivation(to: b); b.activate()
    }
    // Both may be asked for while a second copy is still wondering whether to take over, before there is a bar.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { if hud != nil { arrive(asked: true) }; return false }
    func applicationDockMenu(_ a: NSApplication) -> NSMenu? {
        guard hud != nil else { return nil }
        let m = NSMenu()
        for (t, s) in [(hud.model.mic ? "停止听" : "开始听", #selector(toggleMic)), ("打字…", #selector(openTyping)), ("停止任务", #selector(stopAll)), ("设置…", #selector(openSettings))] { let i = NSMenuItem(title: t, action: s, keyEquivalent: ""); i.target = self; m.addItem(i) }
        return m
    }
    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: "说一句话，它替你操作这台 Mac。\n语音在本机识别，决策用 \(Models.name)。\n声纹模型：pyannote / WeSpeaker，FluidInference 转换，CC BY 4.0。", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])])
    }
    /// The app's own mark for the menu bar: a pointer going under, one ring on the water.
    static func mark() -> NSImage {
        let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let g = NSGraphicsContext.current?.cgContext else { return false }
            let a = 28.0 * .pi / 180, v: [(Double, Double)] = [(0, -7.6), (4.9, 1.2), (1.6, 0.7), (1.6, 7), (-1.6, 7), (-1.6, 0.7), (-4.9, 1.2)]
            let p = v.map { CGPoint(x: 9.4 + $0.0 * cos(a) - $0.1 * sin(a), y: 8.3 + $0.0 * sin(a) + $0.1 * cos(a)) }, path = CGMutablePath()
            path.addLines(between: p); path.closeSubpath()
            g.setLineJoin(.round); g.setLineWidth(1); g.addPath(path); g.drawPath(using: .fillStroke)
            let ring = CGRect(x: 1, y: 10.2, width: 12.6, height: 4)
            // The far side of the ring passes behind the pointer.
            g.saveGState(); g.setLineWidth(1.1); g.addRect(CGRect(x: 0, y: 0, width: 18, height: 18)); g.addPath(path.copy(strokingWithWidth: 2.4, lineCap: .round, lineJoin: .round, miterLimit: 1)); g.addPath(path); g.clip(using: .evenOdd)
            g.strokeEllipse(in: ring); g.restoreGState()
            return true
        }
        i.isTemplate = true; return i
    }
    func applicationWillTerminate(_ n: Notification) { control?.stop(); Ledger.shared.flush() }

    private func menu() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.mark(); item.button?.setAccessibilityLabel("Dive")
        let mm = NSMenu()
        for (t, s, k) in [("开关麦克风", #selector(toggleMic), ""), ("打字…", #selector(openTyping), ""), ("停止", #selector(stopAll), ""), ("用量…", #selector(openUsage), ""), ("设置…", #selector(openSettings), ",")] {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.target = self; mm.addItem(i)
        }
        mm.addItem(.separator())
        mm.addItem(NSMenuItem(title: "退出 Dive", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = mm
        // Accessory apps still need an Edit menu for paste to work in text fields.
        let main = NSMenu(), e = NSMenuItem(), sub = NSMenu(title: "编辑")
        for (t, s, k) in [("剪切", #selector(NSText.cut(_:)), "x"), ("拷贝", #selector(NSText.copy(_:)), "c"), ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a")] { sub.addItem(NSMenuItem(title: t, action: s, keyEquivalent: k)) }
        e.submenu = sub
        let own = NSMenuItem(), o = NSMenu(title: "Dive")
        for (t, s, k) in [("关于 Dive", #selector(about), ""), ("设置…", #selector(openSettings), ",")] { let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.target = self; o.addItem(i) }
        o.addItem(.separator()); o.addItem(NSMenuItem(title: "退出 Dive", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        own.submenu = o; main.addItem(own); main.addItem(e); NSApp.mainMenu = main
    }
    private func keys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, p in
            let d = Unmanaged<Delegate>.fromOpaque(p!).takeUnretainedValue()
            DispatchQueue.main.async { MainActor.assumeIsolated { d.toggleMic() } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x44495645, id: 1), GetApplicationEventTarget(), 0, &hotkey)
        NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == 53 { MainActor.assumeIsolated { self?.esc() } } }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == 53 { MainActor.assumeIsolated { self?.esc() } }; return e }
    }
    private func esc() {
        if nowMs() - lastEsc < 1000 { lastEsc = 0; stopAll() } else { lastEsc = nowMs() }
    }
    @objc func stopAll() { ear.stopped(); agent.stop(); if hud.model.mic || voice.running { voice.stop(); hud.model.mic = false; hud.model.level = 0; hud.model.heard = "" } }
    @objc func openTyping() { hud.openTyping() }
    private var welcome: NSWindow?, welcomed: NSObjectProtocol?
    private func openWelcome(_ then: @escaping () -> Void) {
        let w = Welcome.window(Welcome(close: { [weak self] in self?.welcome?.close() })); welcome = w
        welcomed = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let o = self?.welcomed { NotificationCenter.default.removeObserver(o) }; self?.welcomed = nil; self?.welcome = nil; then() }
        }
        NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
    }
    @objc private func openUsage() { showSettings(.cost) }
    func showSettings(_ page: SettingsView.Page) { openSettings(); DispatchQueue.main.async { SettingsView.turn.send(page) } }
    @objc func openSettings() {
        if settings == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Dive 设置"; w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(begin: { [weak self] in guard let self else { return }; self.settings?.close(); if !self.hud.model.mic { self.toggleMic() } }))
            w.setContentSize(NSSize(width: 860, height: 640)); w.center()
            settings = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }
    private func ready() -> Bool {
        if !AXIsProcessTrusted() { hud.model.status = "还没有辅助功能权限"; openSettings(); return false }
        if !Brain.shared.ready { hud.model.status = "还没有填 \(Models.name) 的密钥"; openSettings(); return false }
        return true
    }
    @objc func toggleMic() {
        if hud.model.mic { let left = voice.tail(); voice.stop(); Task { ear.off(await left()) }; hud.model.mic = false; hud.model.level = 0; hud.model.heard = ""; if !agent.busy { hud.model.status = "麦克风已关" }; return }
        guard ready() else { return }
        hud.model.mic = true
        hud.model.status = Voiceprint.shared.enrolled || hinted ? "在听" : "在听。到设置里录一段声音，就只听你的"
        hinted = true
        agent.preheat()
        Task { async let w: Void? = try? Brain.shared.warm(); await voice.start(); _ = await w }
    }
    func type(_ t: String) {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, ready() else { return }
        hud.model.heard = s
        bubble.dismiss()
        // Typed by hand, so spelled as meant.
        var once = Set<String>(); Hotwords.see(s, once: &once)
        ear.typed(s)
    }

    // MARK: speech → ear → agent

    func heard(_ e: Voice.Event) {
        let m = hud.model
        switch e {
        case .level(let v): let x = CGFloat(v); if abs(m.level - x) > 0.002 { m.level = x }
        case .partial(let u):
            Wall.shared.heard(); spokeAt = nowMs()
            if m.heard.isEmpty { hud.follow() }
            m.heard = Hotwords.fix(u.text); m.offer = nil
            if !warmed { warmed = true; agent.preheat() }
            ear.partial(u)
        case .lull(let u): ear.lull(u); quiet = (u.id, u.text.folded)
        case .pause(let u): ear.pause(u)
        case .resumed(let id): ear.resumed(id)
        case .final(let u):
            Wall.shared.heard(); spokeAt = max(spokeAt, nowMs() - voice.silence)
            warmed = false
            // Lengths only: what was said is written down later, and only if it was meant for Dive.
            Trace.shared.log("heard", ["len": u.text.count, "early": quiet.0 == u.id && quiet.1 == u.text.folded, "quiet": Int(voice.silence), "who": "\(u.who)", "mixed": !u.words.isEmpty].merging(Prefs.headless ? ["s": u.text, "own": u.own, "turns": Voiceprint.shared.last] : [:]) { x, _ in x })
            Task.detached(priority: .utility) { [t = u.text] in Apps.mentioned(in: t) }
            if Talk.isNoise(Talk.clean(u.text)), !agent.busy { m.heard = "" }
            ear.final(u)
        case .failed(let s): ear.lost(); m.mic = false; m.level = 0; m.status = s; Trace.shared.log("voice_error", ["e": s])
        // Nothing can be heard yet. The bar says so, rather than that it is listening.
        case .fetching(let on): m.status = on ? "听写装好就能说" : "装好了，说吧"
        }
    }

    // MARK: Hands

    var busy: Bool { agent.busy }
    var acted: Bool { agent.acted }
    var awaiting: Bool { agent.awaiting }
    var askedAt: Double? { hud.confirming ? hud.askedAt : nil }
    func start(_ goal: String, hold: Hold) { agent.start(goal, hold: hold, goesOn: aim.goesOn(goal)) }
    func allow(_ h: Hold) { agent.allow(h) }
    func add(_ s: String, urgent: Bool, goal: String?) { agent.add(s, urgent: urgent, goal: goal) }
    func also(_ s: String, urgent: Bool) { agent.also(s, urgent: urgent) }
    func release(_ goal: String) { agent.release(goal) }
    func retreat() { agent.retreat() }
    func halt() { agent.stop(); hud.model.heard = "" }
    func freeze(_ on: Bool) { agent.freeze(on) }
    func answer(_ yes: Bool) { hud.resolve(yes) }
    func stranger(_ len: Int, yes: Bool) {
        Trace.shared.log("stranger", ["len": len, "yes": yes])
        if yes { hud.model.status = "没把握是你在确认，请点按钮"; return }
        if !agent.busy { hud.model.heard = ""; hud.model.status = "不是你的声音，没理会" }
    }
    func ignored(_ s: String, sure: Bool) {
        Trace.shared.log("chat", ["len": s.count, "sure": sure])
        guard !agent.busy else { return }
        hud.model.heard = ""
        if sure { hud.model.status = "在听"; return }
        // Nobody has to say it again: what comes next may make it clear, and until then one press is enough.
        hud.model.status = aim.unclear(s) ? "听到了，接着说" : "听到了，没当成是对我说的"; hud.model.offer = s
        fade?.cancel(); fade = Task { [weak self] in try? await Task.sleep(for: .seconds(15)); guard !Task.isCancelled, let m = self?.hud.model, m.offer == s else { return }; m.offer = nil; if self?.agent.busy == false { m.status = "在听" } }
    }

    // MARK: AgentUI

    func agent(task: String?, waiting: Int) {
        let m = hud.model
        m.task = task.map { waiting > 0 ? "\($0) · 做完接着做另外 \(waiting) 件" : $0 } ?? (waiting > 0 ? "马上回到刚才的任务" : "")
        if task != nil { m.heard = "" }
    }
    func agent(status: String, phase: Agent.Phase) {
        let m = hud.model
        let grow = (m.phase == .idle) != (phase == .idle)
        m.status = status; m.phase = phase
        if grow { m.resize() }
        rest?.cancel()
        guard phase == .idle else { return }
        overlay.hide()
        rest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, self.agent.phase == .idle else { return }
            m.heard = ""; m.status = self.voice.running ? "在听" : "点麦克风，说出你想做的事"
        }
    }
    func agent(say: String, more: Bool) {
        if !more { saidLog.append(say); if saidLog.count > 50 { saidLog.removeFirst() } }
        bubble.show(say, more: more)
    }
    func agent(show: [String]) { saidLog.append(show.joined(separator: "\n")); bubble.show(card: show) }
    func agent(ask: String) { saidLog.append(ask); bubble.show(ask, asking: true) }
    func agent(done: String) { bubble.show(done) }
    func fresh() { bubble.dismiss() }
    func confirm(_ what: String, always: String?) async -> Bool? { await hud.confirm(what, always: always) }
    func cancelConfirm() { hud.resolve(false) }
    func cursor(to p: CGPoint, label: String, tap: Bool) { bubble.acted = (p, nowMs()); overlay.move(to: p, label, tap: tap) }

    // MARK: test channel

    /// Where the red thing of the test window is in this very picture, in thousandths.
    static func red(_ k: Reflex.Small) -> [Double]? {
        var n = 0, sx = 0, sy = 0
        for y in 0..<k.h { for x in 0..<k.w { let i = (y * k.w + x) * 3; if k.px[i] > 215, k.px[i + 1] < 95, k.px[i + 2] < 95 { n += 1; sx += x; sy += y } } }
        return n > 5 ? [(Double(sx) / Double(n) + 0.5) / Double(k.w) * 1000, (Double(sy) / Double(n) + 0.5) / Double(k.h) * 1000] : nil
    }
    func handle(_ o: [String: Any]) async -> [String: Any] {
        switch o["op"] as? String {
        case "run" where !Prefs.headless, "script" where !Prefs.headless, "observe" where !Prefs.headless, "play" where !Prefs.headless, "checkup" where !Prefs.headless, "mic" where !Prefs.headless, "press" where !Prefs.headless, "overhear" where !Prefs.headless, "press_close" where !Prefs.headless, "ask" where !Prefs.headless, "tidy" where !Prefs.headless: return ["error": "tests run in the headless instance only"]
        case "bubble": if let l = o["card"] as? [String] { bubble.show(card: l, force: true) } else { bubble.show(o["text"] as? String ?? "") }; return ["ok": true]
        case "tidy":
            // Closes only what the tests opened: tabs by exact title, untitled documents by exact text.
            let titles = Set(o["tabs"] as? [String] ?? []), texts = Set(o["texts"] as? [String] ?? []), dry = o["dry"] as? Bool ?? true
            guard let n = o["app"] as? String, let app = Apps.running(n) else { return ["error": "app"] }
            let pid = app.processIdentifier
            return ["r": await Task.detached { () -> [String] in
                var out: [String] = []
                for w in AX.elems(AX.app(pid), kAXWindowsAttribute) {
                    var queue = [w], i = 0, tabs: [(AXUIElement, String)] = [], body: String?
                    while i < queue.count, i < 900 {
                        let e = queue[i]; i += 1
                        let r = AX.str(e, kAXRoleAttribute)
                        if r == "AXTextArea", body == nil { body = AX.str(e, kAXValueAttribute) }
                        if r == "AXRadioButton" || AX.str(e, kAXSubroleAttribute) == "AXTabButton" { tabs.append((e, [kAXTitleAttribute, kAXDescriptionAttribute].map { AX.str(e, $0) }.first { !$0.isEmpty } ?? "")) }
                        if r != "AXWebArea" { queue += AX.elems(e, kAXChildrenAttribute) }
                    }
                    let ours = { (name: String) in titles.contains(where: { name == $0 || name.hasPrefix($0 + " - ") }) }
                    // The whole window may go only when every single tab in it came from the tests.
                    if !dry, !tabs.isEmpty, tabs.allSatisfy({ ours($0.1) }), let x = AX.elem(w, kAXCloseButtonAttribute) {
                        AXUIElementPerformAction(x, kAXPressAction as CFString); out.append("关闭窗口，含 \(tabs.count) 个测试标签"); usleep(500_000); continue
                    }
                    for (t, name) in tabs {
                        guard titles.contains(where: { name == $0 || name.hasPrefix($0 + " - ") }) else { if o["list"] as? Bool == true { out.append("保留 " + String(name.prefix(6)) + "…") }; continue }
                        out.append("关闭标签 " + name)
                        if !dry, let x = AX.elems(t, kAXChildrenAttribute).last(where: { AX.str($0, kAXRoleAttribute) == "AXButton" }) { AXUIElementPerformAction(x, kAXPressAction as CFString); usleep(250_000) }
                    }
                    let title = AX.str(w, kAXTitleAttribute)
                    if !texts.isEmpty, title.hasPrefix("Untitled"), let b = body {
                        guard texts.contains(b.trimmingCharacters(in: .whitespacesAndNewlines)) else { out.append("保留 \(title)，内容对不上，\(b.count) 字"); continue }
                        out.append("关闭 \(title)")
                        if !dry, let x = AX.elem(w, kAXCloseButtonAttribute) {
                            AXUIElementPerformAction(x, kAXPressAction as CFString); usleep(700_000)
                            var q = AX.elems(AX.app(pid), kAXWindowsAttribute), k = 0
                            while k < q.count, k < 500 {
                                let e = q[k]; k += 1
                                if AX.str(e, kAXRoleAttribute) == "AXButton", ["Delete", "Don’t Save", "Don't Save", "删除", "不存储"].contains(AX.str(e, kAXTitleAttribute)) { AXUIElementPerformAction(e, kAXPressAction as CFString); usleep(500_000); break }
                                if AX.str(e, kAXRoleAttribute) != "AXTextArea" { q += AX.elems(e, kAXChildrenAttribute) }
                            }
                        }
                    }
                }
                return out
            }.value]
        case "state":
            return ["ax": AXIsProcessTrusted(), "screen": CGPreflightScreenCaptureAccess(), "mic": AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, "key": Brain.shared.ready, "busy": agent.busy, "phase": agent.phase.rawValue, "status": hud.model.status, "confirm": hud.model.confirm ?? "", "summary": agent.lastSummary, "said": saidLog, "pid": getpid(), "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""]
        case "run":
            guard let t = o["text"] as? String, let n = o["app"] as? String, let r = Apps.running(n) else { return ["error": "text and a running app are required"] }
            agent.pinned = r.processIdentifier; agent.besides = Set((o["besides"] as? [String] ?? []).compactMap { Apps.running($0)?.processIdentifier }); agent.pure = o["pure"] as? Bool ?? false
            type(t); return ["ok": true]
        case "tune":
            if let v = o["tight"] as? Bool { AX.tight = v }; if let v = o["spots"] as? Bool { AX.spots = v }; if let v = o["once"] as? Bool { Agent.once = v }; if let v = o["keep"] as? Int { Agent.keep = v }; if let v = o["chase"] as? Bool { Chase.on = v }; if let v = o["lead"] as? Double { Chase.lead = v }; if let v = o["rut"] as? Bool { Rut.on = v }; if let v = o["thread"] as? Bool { Agent.thread = v }; if let v = o["muse"] as? Bool { Agent.muse = v }
            return ["tight": AX.tight, "spots": AX.spots, "once": Agent.once, "keep": Agent.keep]
        case "portraits":
            // Pictures of the menu bar mark and the settings, to look at without opening anything on the person's screen.
            let dir = o["dir"] as? String ?? NSTemporaryDirectory()
            func save(_ r: NSBitmapImageRep?, _ n: String) { try? r?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + n)) }
            let big = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 360, pixelsHigh: 90, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            if let big {
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: big)
                NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 360, height: 90).fill()
                let m = Self.mark(); m.draw(in: NSRect(x: 9, y: 9, width: 72, height: 72)); m.draw(in: NSRect(x: 120, y: 27, width: 36, height: 36)); m.draw(in: NSRect(x: 190, y: 36, width: 18, height: 18))
                NSGraphicsContext.restoreGraphicsState(); save(big, "mark.png")
            }
            for p in SettingsView.Page.allCases {
                let v = NSHostingView(rootView: SettingsView(page: p)); let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 860, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false; w.contentView = v; w.setContentSize(NSSize(width: 860, height: 640)); w.orderBack(nil); v.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(350))
                if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); save(r, "settings-\(p).png") }
                w.close()
            }
            return ["ok": true]
        case "js": let r = await Scratch.shared.run(o["code"] as? String ?? "", seconds: o["seconds"] as? Double ?? 6); return ["ok": r.ok, "text": r.text, "acts": r.acts, "made": Scratch.shared.made]
        case "meter": return ["n": Meter.today.n, "yuan": Meter.today.yuan, "held": Wall.shared.held, "task": Meter.task, "capturing": agent.capturing, "chased": agent.chased, "driven": agent.reflexFired, "reflexes": agent.reflexes, "rules": agent.memo]
        case "lean": Agent.lean = o["on"] as? Bool ?? true; return ["ok": true]
        case "front": Prefs.bringFront = o["on"] as? Bool ?? true; return ["ok": true]
        case "overhear": spoken += 1; Wall.shared.heard(); spokeAt = nowMs(); ear.final(Utterance(id: 1_000_000 + spoken, at: nowMs(), text: o["text"] as? String ?? "")); return ["ok": true]
        case "talk" where Prefs.headless:
            // What was heard before, and one more sentence: is it for Dive, and which of the earlier ones belong with it?
            var out: [[String: Any]] = []; let was = aim.situation, old = aim.follow; defer { aim.situation = was; aim.follow = old; aim.forget() }
            if let p = o["prompt"] as? String { aim.follow = p }
            for c in o["cases"] as? [[String: Any]] ?? [] {
                aim.recall((c["heard"] as? [[Any]] ?? []).compactMap { x in (x[0] as? Double).flatMap { t in (x[1] as? String).map { (t, $0) } } })
                if let x = c["context"] as? String { aim.situation = { x } } else { aim.situation = { "Dive 空闲" } }
                let s = c["s"] as? String ?? "", r = Aim.rule(s, busy: aim.pending); Wall.shared.heard(); Wall.shared.question()
                let t = nowMs(), yes = r == .task ? true : r == .chat ? false : await aim.weigh(s, during: nil, at: nowMs()).value
                out.append(["task": yes, "rule": "\(r)", "full": yes ? aim.full(s) : "", "wait": aim.unclear(s), "ms": Int(nowMs() - t)])
            }
            return ["r": out]
        case "aim":
            let l = o["lines"] as? [String] ?? [], was = aim.situation, alone = aim.beside; if let c = o["beside"] as? String { aim.beside = { _ in c } }; if let p = o["prompt"] as? String { aim.rival = p }; defer { aim.beside = alone; aim.rival = Brain.rival }; if let c = o["context"] as? String { aim.situation = { c } }; defer { aim.situation = was }
            var r: [[String: Any]] = []
            let on = o["busy"] as? Bool ?? false
            for s in l { Wall.shared.heard(); if o["ration"] as? Bool != true { Wall.shared.question() }; let r0 = Aim.rule(s, busy: on), k = r0 == .task && !Aim.called(s) && aim.contested(nowMs()) ? .unsure : r0, t = nowMs(); let yes = k == .unsure && o["local"] as? Bool != true ? await aim.weigh(s, during: o["during"] as? String, at: nowMs()).value : k == .task; r.append(["s": s, "rule": "\(k)", "task": yes, "ms": Int(nowMs() - t)]) }
            return ["r": r]
        case "stop": ear.stopped(); agent.stop(); return ["ok": true]
        // Tests may decline a confirmation, never grant one.
        case "deny": hud.resolve(false); return ["ok": true]
        // Says yes for the tester, on the hidden copy only and only to the button it names.
        case "grant" where Prefs.headless: guard let w = o["to"] as? String, w.count > 2, let q = hud.model.confirm, q.contains(w), !q.contains("鼠标") else { return ["ok": false] }; hud.resolve(true); return ["ok": true]
        case "settings": openSettings(); return ["ok": true]
        case "ask_screen": SettingsModel().askScreen(); return ["ok": true]
        case "ask":
            // Shows the model one test window and returns its plain answer.
            guard let q = o["text"] as? String, let n = o["app"] as? String, Apps.running(n) != nil else { return ["error": "text and app"] }
            let shot = o["blind"] as? Bool == true ? nil : await agent.look(n, desktop: false).shot
            var img = shot?.jpeg
            if let j = img, let z = o["form"] as? [Double], z.count == 3 { img = LiveView.reshape(j, to: CGSize(width: z[0], height: z[1]), pad: z[2] > 0) }
            if let j = img, let px = o["px"] as? Double { img = LiveView.shrink(j, to: px) }
            let sys = o["real"] as? Bool == true ? Brain.system(Models.pick("fast")) : o["system"] as? String ?? "按要求回答。"
            Brain.shared.direct = o["direct"] as? Bool ?? false; defer { Brain.shared.direct = false }
            do { let g = try await Brain.shared.once([Msg(role: "system", text: sys), Msg(role: "user", text: q, image: img)], think: o["think"] as? Bool ?? false, as: Models.pick("fast"), why: .trial, claim: { true }, onTail: { _ in }) { _ in }
                return ["red": shot?.look.flatMap { Self.red($0) } ?? [], "answer": g.text, "ms": Int(g.total), "ttft": Int(g.ttft), "line": Int(g.firstLine), "in": g.usage.prompt, "hit": g.usage.cached, "out": g.usage.output, "kb": (img?.count ?? 0) / 1024] } catch { return ["error": error.localizedDescription] }
        case "checkup":
            // Tests may describe a stand-in service; a real one uses the saved key.
            var p = Models.pick("fast")
            if let m = o["model"] as? String { p = Profile(id: "test-" + m, name: m, base: o["base"] as? String ?? p.base, model: m); Models.all = Models.all.filter { $0.id != p.id } + [p] }
            let r = await Models.check(p)
            if o["use"] as? Bool == true { Models.choose("fast", r.id) }
            return ["report": r.report, "fit": r.fit ?? false, "space": r.space.rawValue, "refuses": Array(r.refuses)]
        case "brain" where Prefs.headless:
            // A stand-in service on this Mac, set up and switched to the way the settings do it.
            if let b = o["base"] as? String {
                guard let a = Models.address(b) else { return ["error": "address"] }
                var p = Profile(id: Models.otherID, name: o["name"] as? String ?? "甲", base: a, model: o["name"] as? String ?? "甲"); Models.put(p)
                do { let ids = try await Brain.shared.list(p); if let m = Models.match(p.model, ids) { p.model = m; Models.put(p) } } catch { return ["error": error.localizedDescription] }
                if o["check"] as? Bool == true { _ = await Models.check(p) }
            }
            if let u = o["use"] as? String { Models.use(u) }
            let p = Models.pick("fast"); return ["id": p.id, "name": p.name, "model": p.model, "report": p.report, "refuses": Array(p.refuses).sorted(), "ready": Brain.shared.ready, "unpriced": Meter.unpriced]
        case "setup" where Prefs.headless:
            // The same steps the settings page takes, against a stand-in service on this Mac.
            let m = ModelForm(o["slot"] as? String ?? Models.otherID), first = [m.base, m.name]
            if let u = o["url"] as? String { m.base = u }; if let n = o["model"] as? String { m.name = n }; if let k = o["key"] as? String { m.key = k }
            if o["forget"] != nil { m.forget(); try? await Task.sleep(for: .milliseconds(200)) } else if o["restore"] != nil { m.restore() } else if o["look"] == nil { m.setUp(o["choose"] as? String) }
            for _ in 0..<300 { try? await Task.sleep(for: .milliseconds(100)); if !m.checking { break } }
            let p = Models.slot(m.id); return ["note": m.note, "offers": m.offers, "model": p?.model ?? "", "base": p?.base ?? "", "title": m.title, "genuine": m.genuine, "ready": m.ready, "saved": m.saved, "first": first, "kept": p?.offers ?? [], "ok": m.home]
        case "warm": let t = nowMs(); do { try await Brain.shared.warm(); return ["ms": Int(nowMs() - t)] } catch { return ["error": error.localizedDescription] }
        case "script": return ["r": await agent.runScript(o["lines"] as? [String] ?? [], on: o["app"] as? String, reuse: o["reuse"] as? Bool ?? false, goal: o["goal"] as? String ?? "")]
        case "observe":
            let s = await agent.look(o["app"] as? String, desktop: o["desktop"] as? Bool ?? false)
            var r: [String: Any] = ["text": s.text, "secure": s.snap.hasSecure, "buried": s.snap.buried, "ms": Int(s.ms), "ax_ms": Int(s.snap.ms), "crop": "\(s.crop)"]
            if let k = s.shot?.look, let q = Self.red(k) { r["red"] = q }
            if let j = s.shot { r["size"] = "\(j.size)"; r["bytes"] = j.jpeg.count; if let f = o["save"] as? String { try? j.jpeg.write(to: URL(fileURLWithPath: f)) } }
            return r
        case "ink" where Prefs.headless:
            // What the person would see: the target window, or an empty desktop, with the drawing on top.
            guard let f = o["save"] as? String else { return ["said": ink.said, "letters": Prefs.letters, "places": ink.places] }
            var j: Data?, c = NSScreen.screens.first.map { CGRect(origin: .zero, size: $0.frame.size) } ?? .zero
            if let n = o["app"] as? String { let s = await agent.look(n, desktop: false); j = s.shot?.jpeg; c = s.crop }
            else if let g = o["on"] as? String { j = LiveView.jpeg(CIImage(color: g == "dark" ? CIColor(red: 0.13, green: 0.14, blue: 0.17) : CIColor(red: 0.93, green: 0.94, blue: 0.96)).cropped(to: CGRect(x: 0, y: 0, width: c.width * 1.3, height: c.height * 1.3))) }
            guard let j else { return ["error": "没有底图"] }
            try? (ink.over(j, crop: c) ?? j).write(to: URL(fileURLWithPath: f)); return ["said": ink.said, "letters": Prefs.letters]
        #if DEV
        case "panel" where Prefs.headless:
            // The real thing, animation and all, on a window nobody sees: what is on it after so many milliseconds.
            Ink.apart = true; let k = Ink(); Ink.apart = false; defer { k.wipe(nil) }
            var m = Markup(); let dir = o["dir"] as? String ?? NSTemporaryDirectory(), t0 = nowMs()
            for l in o["lines"] as? [String] ?? [] { for x in m.feed(l) { if case .command(let c) = Parser.parse(x) { switch c { case .sheet(let d, let p): k.open(d ?? .screen, p, crop: .zero, tie: nil); case .ink(let s) where !s.isEmpty: if let w = k.draw(s) { return ["error": w] }; default: break } } } }
            var out: [String] = []
            for ms in o["at"] as? [Double] ?? [200, 2000] {
                try? await Task.sleep(for: .milliseconds(max(1, ms - (nowMs() - t0))))
                guard let id = k.windows.first, let all = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false), let w = all.windows.first(where: { Int($0.windowID) == id }) else { return ["error": "找不到窗口"] }
                let c = SCStreamConfiguration(); c.width = Int(w.frame.width); c.height = Int(w.frame.height); c.showsCursor = false
                guard let i = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: c), let j = LiveView.jpeg(CIImage(cgImage: i).composited(over: CIImage(color: CIColor(red: 0.3, green: 0.33, blue: 0.38)).cropped(to: CGRect(x: 0, y: 0, width: i.width, height: i.height)))) else { return ["error": "截不到"] }
                try? j.write(to: URL(fileURLWithPath: dir + "/panel-\(Int(ms)).jpg")); out.append("\(Int(nowMs() - t0))")
            }
            return ["at": out]
        #endif
        #if DEV
        case "sees" where Prefs.headless: let s = await agent.sees(); return ["shot": s.shot != nil, "pid": Int(s.snap.pid), "windows": s.windows, "chars": s.text.count]
        case "touch" where Prefs.headless: Agent.touched = true; return ["ok": true]
        #endif
        case "press_close": return ["closed": await bubble.pressClose()]
        case "press":
            let how = o["how"] as? String ?? "post", pts = (o["at"] as? [[Double]] ?? [[37, 34]]).map { CGPoint(x: $0[0], y: $0[1]) }
            // The question is a dummy: nothing is waiting on the answer except this test.
            var answer = "没回答", opened = 0
            let old = hud.model.settings; hud.model.settings = { opened += 1 }; defer { hud.model.settings = old }
            if o["ask"] as? Bool == true { Task { answer = await hud.confirm("测试问题", always: o["always"] as? String) .map { $0 ? "确认" : "取消" } ?? "超时" }; try? await Task.sleep(for: .milliseconds(450)) }
            let r = await hud.press(pts, wait: o["wait"] as? Int ?? 450, how: how)
            // Long enough for a start that was already under way to finish, if it wrongly does.
            if o["wait"] != nil { try? await Task.sleep(for: .milliseconds(900)) }
            let on = voice.running || (o["wait"] != nil && voice.live)
            if voice.running { voice.stop() }; hud.resolve(nil); hud.model.mic = false; hud.model.typing = false; hud.model.resize()
            return ["r": r, "voice": on, "active": NSApp.isActive, "answer": answer, "settings": opened]
        case "mic":
            // Opens the microphone briefly and reports loudness only; words are neither kept nor returned.
            var top: Float = 0, ticks = 0, why = "", words = 0; let t = nowMs(); var first = 0.0
            let old = voice.on
            voice.on = { e in switch e { case .level(let v): ticks += 1; top = max(top, v); if v > 0, first == 0 { first = nowMs() - t }; case .failed(let s): why = s; case .partial: words += 1; default: break } }
            await voice.start(); let up = nowMs() - t
            try? await Task.sleep(for: .seconds(min(6, o["seconds"] as? Double ?? 3)))
            let running = voice.running; voice.stop(); voice.on = old
            return ["started": running, "start_ms": Int(up), "first_sound_ms": Int(first), "ticks": ticks, "peak": Double(top), "heard_updates": words, "others": Company.shared.all.map(\.name), "error": why]
        #if DEV
        case "tabs" where Prefs.headless:
            // Counts and times only.
            let t = nowMs(); await Tabs.shared.refresh(only: nil)
            return ["ms": Int(nowMs() - t), "length": Tabs.shared.line(besides: nil).count, "apps": Tabs.shared.count]
        case "bars" where Prefs.headless:
            // Roles only, never a title.
            guard let app = Apps.running(o["app"] as? String ?? "Safari") else { return ["error": "app"] }
            let pid = app.processIdentifier
            return await Task.detached { () -> [String: Any] in
                let a = AX.app(pid), wins = AX.elems(a, kAXWindowsAttribute), main = AX.elem(a, kAXMainWindowAttribute), focus = AX.elem(a, kAXFocusedWindowAttribute), kids = AX.elems(a, kAXChildrenAttribute)
                var q = (wins + [main, focus].compactMap { $0 }).prefix(1).map { ($0, "W") }, i = 0, out: [String] = []
                while i < q.count, i < 900 {
                    let (e, path) = q[i]; i += 1
                    let r = AX.str(e, kAXRoleAttribute).replacingOccurrences(of: "AX", with: ""), s = AX.str(e, kAXSubroleAttribute).replacingOccurrences(of: "AX", with: "")
                    if r == "TabGroup" || r == "RadioButton" || s.contains("Tab") { out.append("\(i) \(path)>\(r).\(s)") }
                    if r == "WebArea" { continue }
                    q += AX.elems(e, kAXChildrenAttribute).map { ($0, path + ">" + r) }
                }
                return ["windows": wins.count, "main": main != nil, "focus": focus != nil, "kids": kids.map { AX.str($0, kAXRoleAttribute) }, "nodes": i, "hits": Array(out.prefix(6)), "n": out.count]
            }.value
        case "fetch" where Prefs.headless:
            // A tiny file through the same download as the speech model: whole, broken off, and wrong.
            let m = EarModel(id: "test-fetch", title: "t", repo: o["repo"] as? String ?? "", parts: [.init(name: "f", remote: o["file"] as? String ?? "", size: Int64(o["size"] as? Int ?? 0), sum: o["sum"] as? String ?? "")])
            if let part = o["part"] as? String { try? FileManager.default.createDirectory(at: m.folder, withIntermediateDirectories: true); try? Data(part.utf8).write(to: m.folder.appendingPathComponent("f.part")) }
            EarStore.chunk = Int64(o["chunk"] as? Int ?? 16 << 20); defer { EarStore.chunk = 16 << 20 }
            EarStore.down = o["down"] as? [String] ?? []
            if let l = o["later"] as? [String] { Task { while (EarStore.shared.progress ?? 0) < 0.3 { try? await Task.sleep(for: .milliseconds(5)) }; EarStore.down = l } }
            EarStore.shared.fetch(m); let t = nowMs(); while EarStore.shared.progress != nil, nowMs() - t < 50_000 { try? await Task.sleep(for: .milliseconds(50)) }
            EarStore.down = []
            let r: [String: Any] = ["ms": Int(nowMs() - t), "installed": m.installed, "note": EarStore.shared.note, "left": ((try? FileManager.default.contentsOfDirectory(atPath: m.folder.path)) ?? []).sorted()]
            try? FileManager.default.removeItem(at: m.folder); return r
        case "ears" where Prefs.headless:
            if let on = o["on"] as? Bool { Prefs.betterEar = on; if on { Listener.shared.wake() } else { Listener.shared.stop() } }
            let t = nowMs(); while o["wait"] != nil, !Listener.shared.ready, nowMs() - t < 15000 { try? await Task.sleep(for: .milliseconds(50)) }
            return ["ready": Listener.shared.ready, "model": Listener.shared.running, "ms": Int(nowMs() - t)]
        case "update" where Prefs.headless:
            // A release page of its own; `over`: the app to replace. Without it, this very program replaces itself and starts again.
            guard let u = (o["feed"] as? String).flatMap(URL.init(string:)) else { return ["error": "feed"] }
            do {
                guard let f = try await Updates.newest(u, than: o["than"] as? String ?? Updates.current) else { return ["r": "没有更新的"] }
                let mine = o["over"] == nil, app = (o["over"] as? String).map { URL(fileURLWithPath: $0) } ?? Bundle.main.bundleURL
                guard !mine || app.path.contains("/scratchpad/"), Updates.replaceable(app) else { return ["r": "这个位置不能换"] }
                let new = try await Updates.fetch(f) { _ in }; defer { try? FileManager.default.removeItem(at: new.deletingLastPathComponent()) }
                try Updates.place(new, over: app, newer: o["than"] as? String ?? Updates.current)
                if mine { Task { try? await Task.sleep(for: .milliseconds(200)); Updates.reopen(app) } }
                return ["r": "换上了 \(f.version)", "notes": f.notes]
            } catch { return ["r": (error as? Updates.Trouble)?.why ?? "网络：\(error.localizedDescription)"] }
        case "provide" where Prefs.headless:
            if let on = o["declined"] as? Bool { Prefs.earDeclined = on }
            EarStore.shared.refresh(); EarStore.shared.provide(); try? await Task.sleep(for: .milliseconds(o["wait"] as? Int ?? 500)); if o["pause"] != nil { EarStore.shared.stopForTest() }
            return ["installed": EarStore.shared.installed != nil, "progress": EarStore.shared.progress ?? -1, "packed": EarModel.standard.packed != nil, "note": EarStore.shared.note, "folder": EarModel.standard.folder.path]
        case "alone" where Prefs.headless: LiveView.alone = o["on"] as? Bool ?? true; return ["ok": true]
        case "probe" where Prefs.headless:
            // How far the places of words can be trusted on the page in front, by two ways of asking.
            guard let n = o["app"] as? String, let r = Apps.running(n), let w = AX.mainWindow(r.processIdentifier), let page = AX.page(w)?.area else { return ["error": "no page"] }
            return Script.audit(page)
        case "hark" where Prefs.headless:
            // One recording, read in one go, with the words it is told to expect.
            guard let f = o["file"] as? String, let a = try? AVAudioFile(forReading: URL(fileURLWithPath: f)), let b = AVAudioPCMBuffer(pcmFormat: a.processingFormat, frameCapacity: AVAudioFrameCount(a.length)), (try? a.read(into: b)) != nil,
                  let w = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false), let k = AVAudioConverter(from: a.processingFormat, to: w), let c = AVAudioPCMBuffer(pcmFormat: w, frameCapacity: AVAudioFrameCount(Double(a.length) * 16000 / a.processingFormat.sampleRate) + 400) else { return ["error": "读不了"] }
            var given = false; k.convert(to: c, error: nil) { _, s in if given { s.pointee = .endOfStream; return nil }; given = true; s.pointee = .haveData; return b }
            if let x = o["lately"] as? String { Apps.mentioned(in: x) }
            let h = await Listener.shared.read(Array(UnsafeBufferPointer(start: c.floatChannelData![0], count: Int(c.frameLength))), context: o["context"] as? String ?? "", draft: o["draft"] as? String ?? ""), g = o["twice"] == nil ? nil : await Listener.shared.hear(Array(UnsafeBufferPointer(start: c.floatChannelData![0], count: Int(c.frameLength))), thorough: true)
            return ["heard": h?.text ?? "", "sure": Int((h?.sure ?? 0) * 100), "own_sure": Int((g?.sure ?? 0) * 100), "ms": h?.ms ?? 0, "own": g?.text ?? "", "near": Listener.meant(h?.text ?? "")]
        case "words" where Prefs.headless:
            if o["reset"] as? Bool == true { Hotwords.reset() }
            if let f = o["fixes"] as? [String: String] { Hotwords.setFixes(f) }
            if let l = o["see"] as? [String] { for x in l { var once = Set<String>(); Hotwords.see(x, once: &once) } }
            if let k = o["keep"] as? [String] { Hotwords.keep(k) }
            if let l = o["add"] as? [String] { Hotwords.add(l) }; if let w = o["remove"] as? String { Hotwords.remove(w) }
            if let l = o["learn"] as? [String], l.count == 3 { return ["ok": Hotwords.learn(l[0], heard: l[1].isEmpty ? nil : l[1], said: l[2])] }
            let s = Hotwords.store
            return ["own": Hotwords.own.map { $0.word + ($0.heard.isEmpty ? "" : "←" + $0.heard.joined(separator: "/")) }, "learned": Hotwords.learned, "seen": s.seen.mapValues(\.n), "fixes": s.fixes, "guesses": s.guesses, "apps": Apps.spokenNames.count, "fixed": (o["say"] as? [String] ?? []).map { [Talk.clean($0), Hearing.note(Talk.clean($0))] }]
        case "untab" where Prefs.headless:
            // Closes test tabs one by one, each only after making sure it is the one showing. Everything else is left alone.
            let mine = Set(o["tabs"] as? [String] ?? [])
            guard let app = Apps.running("Safari") else { return ["error": "app"] }
            guard Input.idleHard() > (o["idle"] as? Double ?? 20) else { return ["error": "用户正在用电脑", "idle": Input.idleHard()] }
            let pid = app.processIdentifier
            return await Task.detached { () -> [String: Any] in
                guard let w = AX.mainWindow(pid) else { return ["error": "window"] }
                func tabs() -> [(AXUIElement, String)] {
                    var q = [w], i = 0, out: [(AXUIElement, String)] = []
                    while i < q.count, i < 1500 { let e = q[i]; i += 1; let r = AX.str(e, kAXRoleAttribute); if r == "AXRadioButton" || AX.str(e, kAXSubroleAttribute) == "AXTabButton" { out.append((e, [kAXTitleAttribute, kAXDescriptionAttribute].map { AX.str(e, $0) }.first { !$0.isEmpty } ?? "")) }; if r != "AXWebArea" { q += AX.elems(e, kAXChildrenAttribute) } }
                    return out
                }
                let first = tabs(), home = first.first { (AX.attr($0.0, kAXValueAttribute) as? NSNumber)?.intValue == 1 }?.1
                var closed = 0, stuck = 0
                while let t = tabs().first(where: { mine.contains($0.1) }), closed < 80, stuck < 3 {
                    if Input.idleHard() < 1.5 { return ["closed": closed, "error": "用户回来了，停下"] }
                    let n = tabs().count
                    AXUIElementPerformAction(t.0, kAXPressAction as CFString)
                    var ok = false
                    for _ in 0..<12 { usleep(50_000); let now = AX.str(w, kAXTitleAttribute); if now == t.1 || now.hasPrefix(t.1) { ok = true; break } }
                    let shown = AX.str(w, kAXTitleAttribute)
                    guard ok, mine.contains(where: { shown == $0 || shown.hasPrefix($0) }), let c = AX.menuItem(pid, char: "w", mods: .maskCommand) else { stuck += 1; continue }
                    AXUIElementPerformAction(c, kAXPressAction as CFString); usleep(180_000)
                    if tabs().count < n { closed += 1; stuck = 0 } else { stuck += 1 }
                }
                if let home, let t = tabs().first(where: { $0.1 == home }) { AXUIElementPerformAction(t.0, kAXPressAction as CFString) }
                return ["closed": closed, "left": tabs().map(\.1), "stuck": stuck]
            }.value
        case "tree" where Prefs.headless:
            // The bare structure of the page, for seeing how sites mark up their lists.
            guard let app = Apps.running(o["app"] as? String ?? "Safari") else { return ["error": "app"] }
            let want = o["near"] as? String ?? "", up = o["up"] as? Int ?? 4, pid = app.processIdentifier
            return await Task.detached { () -> [String: Any] in
                guard let w = AX.mainWindow(pid), let p = AX.page(w) else { return ["error": "page"] }
                var q = [p.area], i = 0
                while i < q.count, i < 6000 {
                    let e = q[i]; i += 1
                    if [kAXValueAttribute, kAXTitleAttribute].contains(where: { AX.str(e, $0) == want }) {
                        var c = e, chain: [String] = []
                        for _ in 0..<up { guard let u = AX.elem(c, kAXParentAttribute) else { break }; c = u; chain.append(AX.str(c, kAXRoleAttribute) + "/" + AX.str(c, kAXSubroleAttribute) + "/" + AX.str(c, "AXDOMClassList") + "/孩子\(AX.elems(c, kAXChildrenAttribute).count)") }
                        return ["chain": chain]
                    }
                    q += AX.elems(e, kAXChildrenAttribute)
                }
                return ["error": "没找到"]
            }.value
        case "draw_bar" where Prefs.headless:
            let m = HUDModel(); m.task = o["task"] as? String ?? ""; m.status = o["status"] as? String ?? ""; m.heard = o["heard"] as? String ?? ""; m.phase = o["idle"] as? Bool == true ? .idle : .acting; m.mic = true; m.confirm = o["confirm"] as? String; m.always = o["always"] as? String; m.offer = o["offer"] as? String; m.inked = o["inked"] as? Bool ?? false
            let v = NSHostingView(rootView: HUDView(m: m).frame(width: 472).padding(12).background(Color(white: 0.75))); v.frame = NSRect(origin: .zero, size: v.fittingSize)
            v.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(250))
            guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return ["error": "rep"] }
            v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: o["save"] as? String ?? "/tmp/bar.png")); return ["ok": true]
        case "ledger" where Prefs.headless:
            // Figures only, no names: the statistics as they stand, or as they come out of another log.
            let b = (o["log"] as? String).map { f -> Ledger in let x = Ledger(nil); x.recall(URL(fileURLWithPath: f)); return x } ?? Ledger.shared
            if let f = o["show"] as? String { Ledger.shared.recall(URL(fileURLWithPath: f)) }
            let g = b.digest(Ledger.Span(rawValue: o["span"] as? String ?? "") ?? .month), row = { (s: Ledger.Sum) -> [String: Any] in ["n": s.n, "fresh": s.fresh, "cached": s.cached, "out": s.out, "yuan": s.yuan, "blind": s.blind] }
            return ["all": row(g.all), "rest": row(g.rest), "deeds": g.deeds.map { d in row(d.sum).merging(["id": d.id, "end": d.end.rawValue, "ms": d.spent, "len": d.name.count].merging(o["names"] != nil && o["log"] == nil ? ["name": d.name] : [:]) { a, _ in a }) { a, _ in a } }, "bars": g.bars.map { [$0.name, $0.sum.n] as [Any] }, "models": g.models.map { [$0.name, $0.sum.n] as [Any] }]
        case "print" where Prefs.headless:
            // What would be kept of a picture: read as in the work itself, and as it stands on disk after `typed` was typed.
            guard let f = o["file"] as? String, let i = CIImage(contentsOf: URL(fileURLWithPath: f)) else { return ["error": "file"] }
            var pb: CVPixelBuffer?; CVPixelBufferCreate(nil, Int(i.extent.width), Int(i.extent.height), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
            guard let pb else { return ["error": "file"] }; CIContext().render(i, to: pb)
            let t = nowMs(); guard let p = await Print.page(of: CGWindowID(o["id"] as? Int ?? 0), seen: pb, list: o["list"] as? [String] ?? [], sharp: { nil }) else { return ["error": "busy"] }
            return ["ms": Int(nowMs() - t), "hush": p.hush, "why": Print.why, "rows": Print.lines(p.rows, p.width), "disk": Print.lines(Print.veil(p.rows, o["typed"] as? [String] ?? []), p.width)]
        case "tasks" where Prefs.headless: if o["clear"] != nil { Matters.shared.clear() }; return ["books": Matters.shared.books.count, "matter": agent.matter.id, "rounds": agent.matter.rounds, "text": agent.matter.book()]
        case "stakes" where Prefs.headless:
            // What a yes to deleting would touch right now. Only looks.
            let w = await agent.stakes(.erase); return ["count": w.count, "names": w.names, "points": w.at != nil, "asks": Safety.question("删除", w.names.map { $0.oneLine.clipped(40) }, w.count)]
        case "dictation" where Prefs.headless:
            // As if this Mac had no Chinese dictation: it comes in so many seconds, or not at all.
            Dictation.pretend = o["seconds"] as? Double; _ = await Dictation.shared.here(Dictation.transcriber())
            return ["missing": Dictation.shared.missing, "progress": Dictation.shared.progress ?? -1, "status": hud.model.status, "mic": hud.model.mic]
        case "welcome" where Prefs.headless:
            // The real window, out of the way behind everything; `press`: where to click, one after the other, with a picture of each step.
            if let h = o["held"] as? String { EarStore.shared.pretend(h == "metered" ? .metered : h == "offline" ? .offline : nil) }
            var closed = false; let w = Welcome.window(Welcome(close: { closed = true })), v = w.contentView!; EarStore.shared.refresh()
            let s = NSScreen.screens.last?.frame ?? .zero; w.setFrameOrigin(NSPoint(x: s.minX + 8, y: s.minY + 8)); w.orderBack(nil); defer { w.close() }
            var out: [[String: Any]] = []; let spots = o["press"] as? [[Double]] ?? []
            for i in 0...spots.count {
                try? await Task.sleep(for: .milliseconds(o["wait"] as? Int ?? 500)); v.layoutSubtreeIfNeeded()
                if let d = o["save"] as? String, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(d)\(i).png")) }
                out.append(["closed": closed, "progress": EarStore.shared.progress ?? -1, "declined": Prefs.earDeclined, "source": EarStore.shared.source, "note": EarStore.shared.note, "held": EarStore.shared.held.map { "\($0)" } ?? "", "fits": Double(v.fittingSize.height)])
                guard i < spots.count else { break }
                // The way a person's click arrives, without the pointer going there.
                await Input.raw(CGPoint(x: w.frame.minX + spots[i][0], y: (NSScreen.screens.first?.frame.height ?? 0) - w.frame.maxY + spots[i][1]), pid: getpid(), window: CGWindowID(w.windowNumber))
            }
            return ["steps": out]
        case "draw_settings" where Prefs.headless:
            EarStore.shared.refresh()
            // Drawn off screen; nothing appears.
            let h = o["height"] as? Double ?? 1500, v = NSHostingView(rootView: SettingsView(tall: h, span: Ledger.Span(rawValue: o["span"] as? String ?? "") ?? .week, face: UsageView.Face(rawValue: o["face"] as? String ?? "") ?? .yuan, byModel: o["models"] as? Bool ?? false, order: UsageView.Order(rawValue: o["order"] as? String ?? "") ?? .at, opened: o["open"] as? Int, page: SettingsView.Page(rawValue: o["page"] as? String ?? "") ?? .start)); v.frame = NSRect(x: 0, y: 0, width: 860, height: h)
            let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = v
            v.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(o["wait"] as? Int ?? 400))
            guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return ["error": "rep"] }
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: o["save"] as? String ?? "/tmp/settings.png")); return ["ok": true]
        // The test copy has a list of its own; the one in the settings is left alone.
        case "pin" where Prefs.headless: guard let n = o["app"] as? String, let r = Apps.running(n) else { return ["error": "app"] }; agent.pinned = r.processIdentifier; agent.besides = Set((o["besides"] as? [String] ?? []).compactMap { Apps.running($0)?.processIdentifier }); return ["ok": true, "pid": Int(r.processIdentifier)]
        case "direct" where Prefs.headless: Prefs.direct = o["places"] as? [String] ?? []; return ["direct": Prefs.direct]
        case "hide" where Prefs.headless: Prefs.hidden = o["ids"] as? [String] ?? []; return ["hidden": Prefs.hidden, "windows": Apps.windows().map { $0.split(separator: "「")[0] }.map(String.init)]
        case "habits" where Prefs.headless: if let l = o["set"] as? [String] { Habits.set(l) }; return ["all": Habits.all, "in_prompt": Brain.system(Models.pick("fast")).contains("用户的习惯")]
        case "task" where Prefs.headless: return ["task": hud.model.task, "status": hud.model.status]
        case "enroll" where Prefs.headless:
            guard let f = o["file"] as? String, let x = Enroller.read(URL(fileURLWithPath: f)) else { return ["error": "file"] }
            do { let m = try Voiceprint.shared.learn(x, more: o["more"] as? Bool ?? false); let p = Voiceprint.shared.profile!; return ["fit": m, "cut": p.cut, "sure": p.sure] } catch { return ["error": (error as? Voiceprint.Lesson)?.text ?? "\(error)"] }
        case "unenroll" where Prefs.headless: Voiceprint.shared.forget(); return ["ok": true]
        case "unplug" where Prefs.headless:
            // No sound is kept: only how many seconds of it arrived.
            await voice.start(); try? await Task.sleep(for: .seconds(1)); let a = voice.received
            voice.unplug(); try? await Task.sleep(for: .milliseconds(100)); let gone = !voice.live
            try? await Task.sleep(for: .seconds(1.5)); let b = voice.received, on = voice.live
            voice.stop(); await voice.start(); try? await Task.sleep(for: .milliseconds(700)); let c = voice.received; voice.stop()
            return ["before": a, "stopped": gone, "after": b, "live": on, "restarted": c]
        #endif
        case "play":
            guard let f = o["file"] as? String, let n = o["app"] as? String, let r = Apps.running(n) else { return ["error": "file and a running app are required"] }
            agent.pinned = r.processIdentifier
            hud.model.mic = true; defer { hud.model.mic = false }
            do { try await voice.play(file: URL(fileURLWithPath: f)); return ["ok": true] } catch { return ["error": error.localizedDescription] }
        case "mock":
            guard let p = o["port"] as? Int else { return ["error": "port"] }
            Brain.shared.mockPort = p
            return ["ok": true]
        default: return ["error": "op"]
        }
    }
}
