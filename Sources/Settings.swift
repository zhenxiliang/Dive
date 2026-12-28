import AppKit
import AVFoundation
import Combine
import ScreenCaptureKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// One place for a model as the settings show it: what was typed, what is saved, and how the last attempt went.
@MainActor final class ModelForm: ObservableObject {
    let id: String
    @Published var base: String
    @Published var name: String
    @Published var key = ""
    @Published var note: String
    @Published var offers: [String]
    @Published var saved: Bool
    @Published var checking = false
    @Published var inPrice: String { didSet { price() } }
    @Published var outPrice: String { didSet { price() } }
    init(_ id: String) {
        self.id = id
        let p = Models.slot(id), blank = id == Models.mainID && p?.base.isEmpty != false
        base = blank ? Profile.deepseek.base : p?.base ?? ""
        name = blank ? Profile.deepseek.model : p?.genuine == true ? p!.model : p?.name ?? ""
        note = p?.report ?? ""; offers = p?.offers ?? []; saved = KeyStore.present(id)
        inPrice = p?.inPrice.map { "\($0)" } ?? ""; outPrice = p?.outPrice.map { "\($0)" } ?? ""
    }
    private var now: Profile? { Models.slot(id) }
    var title: String { now?.genuine == true ? now!.name : now?.name ?? "" }
    var genuine: Bool { now?.genuine == true }
    /// A model running on this Mac needs no key.
    var home: Bool { Models.address(base).map { Profile(id: "", name: "", base: $0, model: "").local } ?? false }
    /// What is saved can be used, whatever is being typed.
    var ready: Bool { now.map { !$0.model.isEmpty && ($0.local || saved) } ?? false }
    var changed: Bool {
        let b = base.trimmingCharacters(in: .whitespaces), n = name.trimmingCharacters(in: .whitespaces)
        guard let p = now, !p.base.isEmpty else { return false }
        return (Models.address(b) ?? b) != p.base || n != p.name && n != p.model
    }
    func refresh() { let s = KeyStore.present(id); if s != saved { saved = s } }
    private func price() { guard var p = now, !p.base.isEmpty else { return }; p.inPrice = Double(inPrice); p.outPrice = Double(outPrice); Models.put(p) }

    /// Saves what was typed, finds the service's own name for the model, then tries it on two made-up pictures. Nothing from the screen is sent.
    func setUp(_ chosen: String? = nil) {
        if let chosen { name = chosen }
        guard let a = Models.address(base) else { note = "URL 不对，要以 https:// 开头"; return }
        let want = name.trimmingCharacters(in: .whitespaces), k = key.trimmingCharacters(in: .whitespacesAndNewlines), old = now, id = self.id
        guard k.isEmpty || k.count >= 8 && k.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { note = "API Key 格式不对"; return }
        let moved = Models.moved(old, to: a), had = KeyStore.present(id)
        base = a; key = ""; checking = true; note = "正在连接…"
        var p = old.flatMap { $0.base == a && ($0.name == want || $0.model == want) ? $0 : nil } ?? Profile(id: id, name: want, base: a, model: want)
        if p.genuine { p = .deepseek }
        p.inPrice = Double(inPrice); p.outPrice = Double(outPrice)
        Task {
            defer { checking = false; saved = KeyStore.present(id) }
            // From here until the key is settled there is no address it could be sent to.
            if moved { Models.put(.vacant(id)) }
            @MainActor func back() { if let old { Models.put(old) }; note = KeyStore.trouble.isEmpty ? "没能存进钥匙串" : KeyStore.trouble }
            if !k.isEmpty { guard await Task.detached(operation: { KeyStore.save(k, for: id) }).value else { back(); return } }
            // If the old key could not be removed, the new address is not used either: the key would go along to it. The old one is put back.
            else if moved, had { guard await Task.detached(operation: { KeyStore.clear(id) }).value else { back(); return } }
            Models.put(p)
            guard !k.isEmpty || !moved && had || p.local else { note = had ? "换了 URL，要重新填 API Key" : "还没有填 API Key"; return }
            let t = nowMs()
            do {
                offers = try await Brain.shared.list(p)
                p.offers = offers; Models.put(p)
                if !offers.isEmpty {
                    guard let m = Models.match(want, offers) else { note = want.isEmpty ? "连上了，有 \(offers.count) 个模型，选一个" : "这里没有「\(want)」，从 \(offers.count) 个模型里选一个"; return }
                    p.model = m; if p.genuine { p.name = Profile.deepseek.name; name = m }; Models.put(p)
                } else if want.isEmpty { note = "连上了，但它没给模型名单，请写上模型名"; return }
            } catch { note = error.localizedDescription; return }
            // This one needs no trial: it is what Dive was built and tested with.
            if p.genuine { note = "已连接，\(Int(nowMs() - t)) 毫秒"; return }
            note = "正在试它看图准不准…"
            note = await Models.check(p).report
        }
    }
    func forget() { Task { let id = self.id, ok = await Task.detached { KeyStore.clear(id) }.value; saved = KeyStore.present(id); note = ok ? "密钥已删除" : KeyStore.trouble } }
    /// Back to DeepSeek as it came. A key given to another service does not come along.
    func restore() { base = Profile.deepseek.base; name = Profile.deepseek.model; key = ""; inPrice = ""; outPrice = ""; setUp() }
}

@MainActor final class SettingsModel: ObservableObject {
    /// Two places for a model. Each is a URL, an API key and the model to ask for.
    let main = ModelForm(Models.mainID), other = ModelForm(Models.otherID)
    @Published var brain = Prefs.brain { didSet { Models.use(brain) } }
    var form: ModelForm { brain == Models.otherID ? other : main }
    var ok: Bool { form.ready }
    private var links: Set<AnyCancellable> = []
    init() { for f in [main, other] { f.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &links) } }
    @Published var ax = AXIsProcessTrusted()
    @Published var screen = CGPreflightScreenCaptureAccess()
    @Published var mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    @Published var borrow = Prefs.borrowPointer { didSet { Prefs.borrowPointer = borrow } }
    @Published var listenOnOpen = Prefs.listenOnOpen { didSet { Prefs.listenOnOpen = listenOnOpen } }
    @Published var inDock = Prefs.inDock { didSet { Prefs.inDock = inDock; NSApp.setActivationPolicy(inDock ? .regular : .accessory); if !inDock { DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) } } } }
    @Published var atLogin = SMAppService.mainApp.status == .enabled { didSet {
        guard atLogin != (SMAppService.mainApp.status == .enabled) else { return }
        do { if atLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { loginNote = "没设成：\(error.localizedDescription)" }
        if atLogin, SMAppService.mainApp.status == .requiresApproval { loginNote = "还要在系统设置的“登录项”里允许"; SMAppService.openSystemSettingsLoginItems() }
    } }
    @Published var loginNote = ""
    @Published var taskLimit = Prefs.taskLimit { didSet { Prefs.taskLimit = taskLimit } }
    @Published var front = Prefs.bringFront { didSet { Prefs.bringFront = front } }
    @Published var onlyMe = Prefs.onlyMe { didSet { Prefs.onlyMe = onlyMe } }
    @Published var betterEar = Prefs.betterEar { didSet { Prefs.betterEar = betterEar; if betterEar { Listener.shared.wake() } else { Listener.shared.stop() } } }
    @Published var letters = Prefs.letters { didSet { if letters != oldValue { Prefs.letters = letters } } }
    @Published var cursor = Prefs.showCursor { didSet { Prefs.showCursor = cursor } }
    struct Row: Identifiable { let id: String, name: String, icon: NSImage }
    /// Every app on this Mac, the ones switched off first. The order is settled when the page opens, so nothing jumps under the pointer.
    @Published var rows: [Row] = []
    /// Where messages go out without asking.
    @Published var direct = Prefs.direct { didSet { if direct != oldValue { Prefs.direct = direct } } }
    @Published var chats: [String] = []
    func findChats() async { chats = await Task.detached { var seen = Set<String>(); return Apps.installed().map(\.name).filter { Safety.isChat($0) && seen.insert($0).inserted }.sorted() }.value }
    @Published var hidden = Set(Prefs.hidden) { didSet { Prefs.hidden = hidden.sorted() } }
    func list() async {
        let found = await Task.detached { () -> [(String, String, String)] in
            var seen = Set([Bundle.main.bundleIdentifier ?? ""]), out: [(String, String, String)] = []
            for (n, u) in Apps.installed().map({ ($0.name, $0.url) }) + NSWorkspace.shared.runningApplications.filter({ $0.activationPolicy == .regular }).compactMap({ a in a.bundleURL.map { (a.localizedName ?? "", $0) } }) {
                if let id = Bundle(url: u)?.bundleIdentifier, seen.insert(id).inserted { out.append((id, n, u.path)) }
            }
            return out
        }.value
        let off = hidden
        // An app that was removed keeps its switch, so that installing it again does not turn it back on unnoticed.
        let lost = off.filter { h in !found.contains { $0.0 == h } }.map { ($0, $0, "") }
        rows = (found + lost).sorted { a, b in off.contains(a.0) != off.contains(b.0) ? off.contains(a.0) : a.1.localizedStandardCompare(b.1) == .orderedAscending }
            .map { Row(id: $0.0, name: $0.1, icon: $0.2.isEmpty ? NSWorkspace.shared.icon(for: .application) : NSWorkspace.shared.icon(forFile: $0.2)) }
    }
    struct Word: Equatable { let word: String, heard: [String] }
    private static var mine: [Word] { Hotwords.own.map { .init(word: $0.word, heard: $0.heard) } }
    private static var pairs: [(String, String)] { Hotwords.store.fixes.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
    private static var usual: [String] { let o = Set(Hotwords.own.map(\.word)); return (Prefs.words + Hotwords.learned.filter { !Prefs.words.contains($0) }).filter { !o.contains($0) } }
    @Published var own = SettingsModel.mine
    @Published var fixes = SettingsModel.pairs
    @Published var common = SettingsModel.usual
    private func words() {
        let o = Self.mine, p = Self.pairs, c = Self.usual
        if o != own { own = o }; if p.map(\.0) != fixes.map(\.0) || p.map(\.1) != fixes.map(\.1) { fixes = p }; if c != common { common = c }
    }
    func add(_ s: String) { Hotwords.add(s.split(whereSeparator: { "、,，;；\n\t".contains($0) }).map(String.init)); words() }
    func remove(_ w: String) { Hotwords.remove(w); words() }
    func fix(_ a: String, _ b: String) { var d = Hotwords.store.fixes; d[a] = b; Hotwords.setFixes(d); Hotwords.add([b]); words() }
    func unfix(_ a: String) { var d = Hotwords.store.fixes; d[a] = nil; Hotwords.setFixes(d); words() }
    @Published var autoUpdate = Updates.auto { didSet { Updates.auto = autoUpdate } }
    @Published var habits = Habits.all
    let apps = Apps.spokenNames.count
    func refresh() {
        ax = AXIsProcessTrusted(); screen = CGPreflightScreenCaptureAccess()
        mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        EarStore.shared.refresh()
        main.refresh(); other.refresh()
        let s = Prefs.direct; if s != direct { direct = s }; if Prefs.letters != letters { letters = Prefs.letters }
        words()
        let h = Habits.all; if h != habits { habits = h }
    }
    func pane(_ s: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(s)")!) }
    func askAX() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }
    /// Only a real capture attempt puts the app into the system's list.
    func askScreen() {
        let asked = CGRequestScreenCaptureAccess()
        Task {
            _ = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            if !asked { try? await Task.sleep(for: .milliseconds(600)); pane("Privacy_ScreenCapture") }
        }
    }
    func askMic() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .denied { pane("Privacy_Microphone"); return }
        Task { _ = await AVCaptureDevice.requestAccess(for: .audio); refresh() }
    }
}

struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case start = "开始使用", general = "通用", voice = "声音", apps = "应用", words = "词库与习惯", privacy = "隐私", cost = "用量"
        var id: String { rawValue }
        var icon: String { switch self { case .start: "checklist"; case .general: "gearshape"; case .voice: "waveform"; case .apps: "square.grid.2x2"; case .words: "character.book.closed"; case .privacy: "hand.raised"; case .cost: "chart.bar" } }
    }
    var tall = 640.0
    /// How the page of figures opens.
    var span = Ledger.Span.week, face = UsageView.Face.yuan, byModel = false, order = UsageView.Order.at, opened: Int?
    /// Turns the open window to another page.
    static let turn = PassthroughSubject<Page, Never>()
    /// Closes the window and starts listening.
    var begin: () -> Void = {}
    @State var page = Page.start
    @StateObject var m = SettingsModel()
    @StateObject var e = Enroller()
    @ObservedObject private var ears = EarStore.shared
    @State private var find = ""
    @State private var adding = ""
    @State private var wrong = ""
    @State private var right = ""
    @ObservedObject private var updates = Updates.shared
    private func fix() { let a = wrong.trimmingCharacters(in: .whitespaces), b = right.trimmingCharacters(in: .whitespaces); guard a.count > 1, !b.isEmpty, a != b else { return }; m.fix(a, b); wrong = ""; right = "" }
    private func chip(_ w: String, _ more: String?, _ drop: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Text(w).lineLimit(1)
            if let more { Text(more).foregroundStyle(.secondary).lineLimit(1) }
            Button(action: drop) { Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(.secondary) }.buttonStyle(.plain).help("删掉").accessibilityLabel("删掉 \(w)")
        }
        .padding(.horizontal, 10).padding(.vertical, 5).background(.quaternary, in: Capsule())
    }
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var missing: Int { [m.ok, m.ax, m.screen, m.mic].filter { !$0 }.count }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Page.allCases) { p in
                    Button { page = p } label: {
                        HStack(spacing: 8) {
                            Image(systemName: p.icon).frame(width: 18)
                            Text(p.rawValue); Spacer(minLength: 0)
                            if p == .start, missing > 0 { Text("\(missing)").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 1).background(.orange, in: Capsule()).accessibilityLabel("还差 \(missing) 项") }
                        }
                        .padding(.horizontal, 9).padding(.vertical, 6).contentShape(Rectangle())
                        .foregroundStyle(page == p ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(page == p ? Color(red: 0.06, green: 0.55, blue: 0.53) : .clear))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(page == p ? .isSelected : [])
                }
                Spacer()
                if updates.offer != nil { Button { page = .general } label: { Label("有新版", systemImage: "arrow.down.circle.fill") }.buttonStyle(.plain).foregroundStyle(.orange).padding(.leading, 9).padding(.bottom, 2) }
                Text("Dive \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.caption).foregroundStyle(.tertiary).padding(.leading, 9)
            }
            .padding(10).frame(width: 164).background(.quaternary.opacity(0.35))
            Divider()
            Form { content }.formStyle(.grouped).scrollContentBackground(.hidden).task(id: page) { if page == .apps { await m.list() }; if page == .privacy { await m.findChats() } }
        }
        .frame(width: 860, height: tall)
        .onReceive(clock) { _ in m.refresh() }
        .onReceive(Self.turn) { page = $0 }
    }
    @ViewBuilder private var hearing: some View {
        if let p = ears.progress {
            ProgressView(value: p) { Text("正在下载 \(EarModel.standard.title)，\(Int(p * 100))%" + ears.from) }
            HStack { Text("下完会自己用上，不用重开。").foregroundStyle(.secondary); Spacer(); Button("暂停") { ears.pause() } }
        } else if let c = ears.installed {
            Toggle(isOn: $m.betterEar) {
                Text(m.betterEar ? "正在用 \(c.title)" : "正在用系统自带的听写")
                Text("在这台 Mac 上识别，声音不会传出去。热词和应用名会告诉它，它就按这些写。").foregroundStyle(.secondary)
            }
            HStack { Text("占 \(c.gigabytes) 硬盘；关掉麦克风 5 分钟后，内存会还回来。").foregroundStyle(.secondary); Spacer(); Button("删除") { ears.remove() } }
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("现在用的是系统自带的听写，英文名和应用名常常听错。")
                    Text(!ears.note.isEmpty ? ears.note : ears.held == .offline ? "连上网就会自己下载 \(EarModel.standard.title)。" : "换成阿里的千问 \(EarModel.standard.title)，在这台 Mac 上识别，声音不会传出去。").foregroundStyle(.secondary)
                }
                Spacer()
                Button("下载 \(EarModel.standard.gigabytes)") { ears.fetch(.standard) }.buttonStyle(.borderedProminent).tint(Color(red: 0.06, green: 0.55, blue: 0.53))
            }
        }
    }
    @ViewBuilder private var content: some View {
        switch page {
        case .start:
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("说一句话，它替你操作").font(.title3.bold())
                        Text(missing == 0 ? "都准备好了。" : "还差 \(missing) 项就能用。").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("开始听", action: begin).buttonStyle(.borderedProminent).tint(Color(red: 0.06, green: 0.55, blue: 0.53)).controlSize(.large).disabled(!m.ok || !m.ax)
                }
                .padding(.vertical, 4)
            }
            Section("模型") {
                Picker("", selection: $m.brain) {
                    Text(m.main.title.isEmpty ? "模型一" : m.main.title).lineLimit(1).tag(Models.mainID)
                    Text(m.other.title.isEmpty ? "自己的模型" : m.other.title).lineLimit(1).tag(Models.otherID)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.large)
                ModelRows(f: m.form)
            }
            Section("系统权限") {
                row("辅助功能", "点击、输入和读取控件", m.ax, m.askAX)
                row("录屏", "看见目标窗口，授权后要重开 Dive", m.screen, m.askScreen)
                row("麦克风", "听你说话，识别在本机完成", m.mic, m.askMic)
            }
            if ears.installed == nil { Section("听得更准") { hearing } }
            Section("试着说") {
                Text("“往下滚一点”　“打开计算器算 27 乘 13”")
                Text("“在闲鱼搜 27 寸 4K 显示器，列前 5 个的标题和价格”")
            }
        case .general:
            Section("更新") {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        switch updates.state {
                        case .found: Text("Dive \(updates.offer?.version ?? "") 可以装了").font(.title3.bold()); Text("现在是 \(Updates.current)。权限、密钥和词库都会留着，装好后自己重开。").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        case .fetching(let p): Text("正在下载 \(Int(p * 100))%").font(.title3.bold()); ProgressView(value: p)
                        case .placing: Text("正在换上新版").font(.title3.bold())
                        case .checking: Text("正在看有没有新版").font(.title3.bold())
                        case .latest: Text("已经是最新的 \(Updates.current)").font(.title3.bold())
                        case .failed(let s): Text(s).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                        case .idle: Text("Dive \(Updates.current)").font(.title3.bold())
                        }
                    }
                    Spacer()
                    switch updates.state {
                    case .fetching: Button("取消") { updates.cancel() }
                    case .checking, .placing: ProgressView().controlSize(.small)
                    case .found: Button("更新并重开") { updates.install() }.buttonStyle(.borderedProminent).tint(Color(red: 0.06, green: 0.55, blue: 0.53)).controlSize(.large)
                    case .failed where updates.offer != nil: Button("再试一次") { updates.install() }
                    default: Button("检查更新") { updates.check() }
                    }
                }
                if let n = updates.offer?.notes, !n.isEmpty { DisclosureGroup("这一版改了什么") { Text(n.replacingOccurrences(of: "**", with: "")).foregroundStyle(.secondary).textSelection(.enabled) } }
                Toggle(isOn: Binding(get: { m.autoUpdate }, set: { m.autoUpdate = $0 })) {
                    Text("每天看一次有没有新版")
                    Text("只向 GitHub 问版本号，不带任何别的内容。装不装由你点。").foregroundStyle(.secondary)
                }
            }
            Section("打开方式") {
                Toggle(isOn: $m.listenOnOpen) {
                    Text("点开 Dive 就开始听")
                    Text("已经在运行时，再点一次图标也会开始听。").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("在程序坞显示图标", isOn: $m.inDock)
                Toggle(isOn: $m.atLogin) {
                    Text("登录时自动启动")
                    Text(m.loginNote.isEmpty ? "自动启动时只显示浮条，不打开麦克风。" : m.loginNote).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("显示") {
                Picker(selection: $m.letters) {
                    ForEach([(1, "标准"), (1.3, "大"), (1.6, "很大"), (2.2, "最大")] + ([1, 1.3, 1.6, 2.2].contains(m.letters) ? [] : [(m.letters, "\(Int(m.letters * 100))%")]), id: \.0) { v, n in Text(n).tag(v) }
                } label: {
                    Text("Dive 显示的字")
                    Text("也可以直接说“字大一点”。").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("操作") {
                Toggle(isOn: $m.front) {
                    Text("打开应用时切到前台")
                    Text("关掉后，它在后台打开和操作，不打断你手上的事。").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("显示 Dive 的光标", isOn: $m.cursor)
                Toggle(isOn: $m.borrow) {
                    Text("允许临时借用鼠标")
                    Text("只在你没动鼠标时移过去点一下，再移回原处。游戏和部分应用需要。").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("快捷键") {
                LabeledContent("开关麦克风", value: "⌃⌥空格")
                LabeledContent("停止", value: "连按两次 Esc，或说“停”")
            }
        case .voice:
            Section("听写") { hearing }
            Section("只听我的声音") {
                if e.recording {
                    Text("用平时说话的声音读：").font(.caption).foregroundStyle(.secondary)
                    Text(Enroller.script).fixedSize(horizontal: false, vertical: true)
                    ProgressView(value: e.progress)
                    HStack { Text(e.note).font(.caption).foregroundStyle(.secondary); Spacer(); Button("取消", action: e.cancel) }
                } else {
                    if e.enrolled { Toggle("只听我的声音，忽略旁边的人", isOn: $m.onlyMe) }
                    HStack {
                        Text(e.note.isEmpty ? (e.enrolled ? "已经认识你的声音" : "录一段约 12 秒的声音，之后旁边人说话它不会理会") : e.note).foregroundStyle(.secondary)
                        Spacer()
                        Button(e.enrolled ? "再录一段" : "开始录") { e.start(more: e.enrolled) }.disabled(e.working)
                        if e.enrolled { Button("删除", action: e.forget).disabled(e.working) }
                    }
                    Text("只在这台 Mac 上保存一组声音特征，不保存录音，也不上传。常用耳机和内置麦克风时，各录一段会更准。两个人同时说话时分不开。").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .apps:
            Section {
                Text(m.hidden.isEmpty ? "所有应用它都能看。不想给它看的，关掉。" : "关掉了 \(m.hidden.count) 个，它看不到也不能操作。").font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                TextField("", text: $find, prompt: Text("找应用")).labelsHidden().textFieldStyle(.roundedBorder)
            }
            Section {
                ForEach(m.rows.filter { find.isEmpty || $0.name.localizedCaseInsensitiveContains(find) || $0.id.localizedCaseInsensitiveContains(find) }) { a in
                    Toggle(isOn: Binding(get: { !m.hidden.contains(a.id) }, set: { if $0 { m.hidden.remove(a.id) } else { m.hidden.insert(a.id) } })) {
                        HStack(spacing: 10) { Image(nsImage: a.icon).resizable().frame(width: 26, height: 26).accessibilityHidden(true); Text(a.name) }
                    }
                }
            }
        case .words:
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("你的词，它按你的写法听。").font(.title2.bold())
                    HStack {
                        TextField("", text: $adding, prompt: Text("加一个词，按回车")).labelsHidden().textFieldStyle(.roundedBorder).controlSize(.large).onSubmit { m.add(adding); adding = "" }
                        Button("加入") { m.add(adding); adding = "" }.controlSize(.large).disabled(adding.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text("人名、作品名、行话都可以。粘贴一长串也行，用顿号、逗号或换行隔开。").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
            Section(m.own.isEmpty ? "我的词" : "我的词 \(m.own.count) 个") {
                if m.own.isEmpty { Text("还没有。它听错时你纠正一次，就会自己记到这里。").foregroundStyle(.secondary) }
                else { Flow { ForEach(m.own, id: \.word) { w in chip(w.word, w.heard.first.map { "听成过 \($0)" }) { m.remove(w.word) } } } }
            }
            Section("听错就换") {
                ForEach(m.fixes, id: \.0) { f in
                    HStack(spacing: 8) { Text(f.0).foregroundStyle(.secondary); Image(systemName: "arrow.right").foregroundStyle(.tertiary); Text(f.1); Spacer(); Button { m.unfix(f.0) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary).help("不再换").accessibilityLabel("不再换 \(f.0)") }
                }
                HStack(spacing: 8) {
                    TextField("", text: $wrong, prompt: Text("听成了")).labelsHidden().textFieldStyle(.roundedBorder).onSubmit { fix() }
                    Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                    TextField("", text: $right, prompt: Text("应该是")).labelsHidden().textFieldStyle(.roundedBorder).onSubmit { fix() }
                    Button("加入") { fix() }.disabled(wrong.trimmingCharacters(in: .whitespaces).isEmpty || right.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("每次听到都直接换掉。同一个词错过两次，会自己加进来。").foregroundStyle(.secondary)
            }
            Section("常用的") {
                Flow { ForEach(m.common, id: \.self) { w in chip(w, nil) { m.remove(w) } } }
                Text("用过三次以上的词会自动收进来，删掉的不再收。你装的应用（\(m.apps) 个名字）不用加，它都认得。").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("词库只存在这台 Mac 上。分辨听错的词时，会把可能的写法随这句话发给你选的模型。").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !m.habits.isEmpty {
                Section("记住的习惯") {
                    ForEach(m.habits, id: \.self) { h in HStack { Text(h); Spacer(); Button { m.habits.removeAll { $0 == h }; Habits.set(m.habits) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary).help("不再这样做") } }
                    Text("你说过“以后都……”“默认……”的事。会随任务一起发给你选的模型。").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .privacy:
            Section("不用问我，直接做") {
                Text("“发消息”打开后就不再问，直接发。另外几项打开后，只在你自己说了要做的时候才直接做；它自己想做的，还是会问。付款和转账它从来不做，都留给你自己点。").fixedSize(horizontal: false, vertical: true)
                ForEach(Safety.Kind.allCases, id: \.self) { k in
                    Toggle(isOn: Binding(get: { m.direct.contains(k.key) }, set: { m.direct = $0 ? m.direct + [k.key] : m.direct.filter { $0 != k.key } })) {
                        Text(k.title)
                        Text(k.still).foregroundStyle(.secondary)
                    }
                    if k == .send, !m.direct.contains("*") {
                        ForEach(m.chats + m.direct.filter { !m.chats.contains($0) && !$0.hasPrefix("#") }, id: \.self) { a in
                            Toggle(isOn: Binding(get: { m.direct.contains(a) }, set: { m.direct = $0 ? m.direct + [a] : m.direct.filter { $0 != a } })) { Text("只在 \(a) 里直接发").padding(.leading, 14) }
                        }
                    }
                }
            }
            Section("什么会发给 \(Models.name)") {
                Text("只有你下了指令，才会发目标窗口的截图和文字，还有开着的窗口和标签页的名字。做完就不再发，屏幕捕捉也会停掉。").fixedSize(horizontal: false, vertical: true)
                Text("每句话都要判断是不是在叫它做事：只发最近几句的文字，不带画面。一直有人说话时，合在一起问，每 8 秒最多一次。录一段你的声音后，认得出是别人说的就不发。").fixedSize(horizontal: false, vertical: true)
                Text("声音不上传，识别在这台 Mac 上完成。密码框出现时不发截图。").fixedSize(horizontal: false, vertical: true)
            }
            Section("哪些应用它能看") {
                Text("默认都能看，包括券商、支付和密码管理应用：让它操作哪个，那个窗口的截图和文字就会发给你选的模型。").fixedSize(horizontal: false, vertical: true)
                Button("选不给它看的应用") { page = .apps }
            }
        case .cost:
            UsageView(span: span, face: face, models: byModel, order: order, open: opened)
            Section {
                Picker("单个任务花到这么多就停下问我", selection: $m.taskLimit) { ForEach([0.5, 1, 2, 5, 10], id: \.self) { Text($0 < 1 ? "0.5 元" : "\(Int($0)) 元").tag($0) } }
                HStack {
                    Text("只存在这台 Mac 上，留 30 天。金额按模型返回的用量估算，以它的账单为准。" + (Meter.unpriced > 0 ? "有 \(Meter.unpriced) 次用的模型没填价格，没算进金额。" : "")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(); Button("清空任务记录") { Ledger.shared.clear() }
                }
                HStack {
                    Text("它做过的每件事也记在这台 Mac 上，好让它不忘、翻得到：你的原话、记录和结果留 \(Int(Matters.days)) 天，当时画面上的文字留 \(Int(Matters.screens)) 天，不存图，也不存有密码框的画面；替你写的消息只记字数。").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(); Button("让它全忘掉") { Matters.shared.clear() }
                }
            }
            // DeepSeek's prices are known. Any other model's are for the person to say.
            ForEach([m.main, m.other].filter { !$0.genuine && !$0.title.isEmpty }, id: \.id) { PriceRows(f: $0) }
        }
    }
    private func row(_ t: String, _ d: String, _ ok: Bool, _ ask: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) { Text(t); Text(d).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            if ok { Label("已允许", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else { Button("去允许", action: ask) }
        }
    }
}

/// URL, API key and model: the same three for DeepSeek as for any other service.
private struct ModelRows: View {
    @ObservedObject var f: ModelForm
    var body: some View {
        LabeledContent("URL") { TextField("", text: $f.base, prompt: Text("https://…")).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).frame(width: 340) }
        LabeledContent("API Key") { SecureField("", text: $f.key, prompt: Text(f.saved ? "已保存，填新的可以替换" : f.home ? "本机的模型可以不填" : "在这里粘贴")).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).frame(width: 340).onSubmit { f.setUp() } }
        LabeledContent("模型") {
            HStack {
                TextField("", text: $f.name, prompt: Text(f.offers.isEmpty ? "不知道就先空着" : "选一个，或直接写")).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).onSubmit { f.setUp() }
                if !f.offers.isEmpty { Menu("选择") { ForEach(f.offers, id: \.self) { x in Button(x) { f.setUp(x) } } }.fixedSize() }
            }
            .frame(width: 340)
        }
        HStack {
            Text(f.changed && !f.checking ? "改动还没保存" : f.note.isEmpty ? "API Key 只存在本机钥匙串" : f.note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if f.id == Models.mainID, !f.genuine || f.changed { Button("恢复 DeepSeek", action: f.restore).disabled(f.checking) }
            Button("保存并试一下") { f.setUp() }.disabled(f.checking || f.base.isEmpty || f.key.isEmpty && !f.saved && !f.home)
            if f.saved { Button("删除密钥", action: f.forget).disabled(f.checking) }
        }
        if !f.genuine, !f.title.isEmpty { Text("Dive 只用 DeepSeek-V4.1 Flash 测试过，其他模型的速度和质量没法保证。").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    }
}
private struct PriceRows: View {
    @ObservedObject var f: ModelForm
    var body: some View {
        Section(f.title) {
            LabeledContent("每百万字元多少元") {
                HStack { TextField("", text: $f.inPrice, prompt: Text("输入")); TextField("", text: $f.outPrice, prompt: Text("输出")) }.labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).frame(width: 220)
            }
            if f.inPrice.isEmpty || f.outPrice.isEmpty { Text("没填价格就算不出它的花费，上面的花费上限对它也不起作用。").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// Words next to each other, on as many lines as they need.
struct Flow: Layout {
    var gap = 7.0
    private func lay(_ width: Double, _ l: Subviews) -> (CGSize, [CGPoint]) {
        var x = 0.0, y = 0.0, high = 0.0, wide = 0.0, out: [CGPoint] = []
        for v in l { let s = v.sizeThatFits(.init(width: width, height: nil)); if x > 0, x + s.width > width { x = 0; y += high + gap; high = 0 }; out.append(CGPoint(x: x, y: y)); x += s.width + gap; high = max(high, s.height); wide = max(wide, x - gap) }
        return (CGSize(width: wide, height: y + high), out)
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews l: Subviews, cache: inout ()) -> CGSize { lay(p.width ?? 420, l).0 }
    func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews l: Subviews, cache: inout ()) {
        for (v, o) in zip(l, lay(b.width, l).1) { v.place(at: CGPoint(x: b.minX + o.x, y: b.minY + o.y), proposal: .init(width: min(b.width, v.sizeThatFits(.unspecified).width), height: nil)) }
    }
}
