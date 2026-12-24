import AppKit
import AVFoundation
import ScreenCaptureKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class SettingsModel: ObservableObject {
    @Published var key = ""
    @Published var note = ""
    @Published var checking = false
    @Published var saved = KeyStore.present()
    // A model of the person's own: a URL, an API key and the model to ask for.
    @Published var brain = Prefs.brain { didSet { Models.use(brain); otherNote = Models.other?.report ?? "" } }
    @Published var otherSaved = KeyStore.present(Models.otherID)
    @Published var otherBase = Prefs.other?.base ?? ""
    @Published var otherName = Prefs.other?.name ?? ""
    @Published var otherKey = ""
    @Published var otherNote = Prefs.other?.report ?? ""
    @Published var offers = Prefs.other?.offers ?? []
    @Published var inPrice = Prefs.other?.inPrice.map { "\($0)" } ?? "" { didSet { price() } }
    @Published var outPrice = Prefs.other?.outPrice.map { "\($0)" } ?? "" { didSet { price() } }
    private func price() { guard var p = Models.other else { return }; p.inPrice = Double(inPrice); p.outPrice = Double(outPrice); Models.other = p }
    /// A model running on this Mac needs no key.
    var atHome: Bool { Models.address(otherBase).map { Profile(id: "", name: "", base: $0, model: "").local } ?? false }
    var ok: Bool { brain == Models.otherID ? (otherSaved || atHome) && !otherBase.isEmpty && !otherName.isEmpty : saved }
    /// Saves what was typed, finds the service's own name for the model, then tries it on two made-up pictures. Nothing from the screen is sent.
    func setUp(_ chosen: String? = nil) {
        if let chosen { otherName = chosen }
        guard let a = Models.address(otherBase) else { otherNote = "URL 不对，要以 https:// 开头"; return }
        let name = otherName.trimmingCharacters(in: .whitespaces), k = otherKey.trimmingCharacters(in: .whitespacesAndNewlines), old = Models.other
        guard k.isEmpty || k.count >= 8 && k.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { otherNote = "API Key 格式不对"; return }
        // A key belongs to the address it was given for and never follows to another one.
        // One left without its address may not go to any other.
        let moved = old.map { URL(string: $0.base)?.host() != URL(string: a)?.host() } ?? KeyStore.present(Models.otherID)
        otherBase = a; otherKey = ""; checking = true; otherNote = "正在连接…"
        var p = old?.base == a && old?.name == name ? old! : Profile(id: Models.otherID, name: name, base: a, model: name)
        p.inPrice = Double(inPrice); p.outPrice = Double(outPrice)
        Task {
            defer { checking = false; otherSaved = KeyStore.present(Models.otherID) }
            if moved { Models.other = nil }
            if !k.isEmpty { guard await Task.detached(operation: { KeyStore.save(k, for: Models.otherID) }).value else { Models.other = old; otherNote = KeyStore.trouble; return } }
            // If the old key could not be removed, the new address is not used either: the key would go along to it. The old one is put back.
            else if moved, KeyStore.present(Models.otherID) { guard await Task.detached(operation: { KeyStore.clear(Models.otherID) }).value else { Models.other = old; otherNote = KeyStore.trouble; return } }
            // Only now: with the old key still in place, a request could have carried it to the new address.
            Models.other = p
            guard k.isEmpty == false || !moved && KeyStore.present(Models.otherID) || p.local else { otherNote = "换了 URL，要重新填 API Key"; return }
            do {
                offers = try await Brain.shared.list(p)
                p.offers = offers; Models.other = p
                if !offers.isEmpty {
                    guard let m = Models.match(name, offers) else { otherNote = name.isEmpty ? "连上了，有 \(offers.count) 个模型，选一个" : "这里没有「\(name)」，从 \(offers.count) 个模型里选一个"; return }
                    p.model = m; Models.other = p
                } else if name.isEmpty { otherNote = "连上了，但它没给模型名单，请写上模型名"; return }
            } catch { otherNote = error.localizedDescription; return }
            otherNote = "正在试它看图准不准…"
            otherNote = await Models.check(p).report
        }
    }
    func forgetOther() { Task { let ok = await Task.detached { KeyStore.clear(Models.otherID) }.value; otherSaved = KeyStore.present(Models.otherID); otherNote = ok ? "密钥已删除" : KeyStore.trouble } }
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
    @Published var cursor = Prefs.showCursor { didSet { Prefs.showCursor = cursor } }
    struct Row: Identifiable { let id: String, name: String, icon: NSImage }
    /// Every app on this Mac, the ones switched off first. The order is settled when the page opens, so nothing jumps under the pointer.
    @Published var rows: [Row] = []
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
    @Published var words = Prefs.words.joined(separator: "、") {
        didSet { Prefs.words = words.split(whereSeparator: { "、,，\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    }
    private static func list(_ s: String) -> [String] { s.split(whereSeparator: { "、,，\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    @Published var fixes = Hotwords.store.fixes.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "、") {
        didSet {
            var d: [String: String] = [:]
            for x in Self.list(fixes) { let p = x.split(whereSeparator: { "=＝".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }; if p.count == 2, !p[0].isEmpty, !p[1].isEmpty { d[p[0]] = p[1] } }
            Hotwords.setFixes(d)
        }
    }
    @Published var learned = Hotwords.learned
    @Published var habits = Habits.all
    func drop(_ w: String) { learned.removeAll { $0 == w }; Hotwords.keep(learned) }
    let apps = Apps.spokenNames.count
    func refresh() {
        ax = AXIsProcessTrusted(); screen = CGPreflightScreenCaptureAccess()
        mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        EarStore.shared.refresh()
        saved = KeyStore.present(); otherSaved = KeyStore.present(Models.otherID)
        let l = Hotwords.learned; if l != learned { learned = l }
        let h = Habits.all; if h != habits { habits = h }
    }
    func save() {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.count >= 8, k.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { note = "密钥格式不对"; return }
        key = ""; note = "正在保存…"; checking = true
        Task {
            let ok = await Task.detached { KeyStore.save(k, for: "deepseek") }.value
            saved = KeyStore.present(); checking = false
            if ok { test() } else { note = KeyStore.trouble }
        }
    }
    func test() {
        checking = true; note = "正在连接…"
        Task {
            let t = nowMs()
            do { try await Brain.shared.warm(.deepseek); note = "已连接，\(Int(nowMs() - t)) 毫秒" } catch { note = error.localizedDescription }
            checking = false
        }
    }
    func forget() { Task { let ok = await Task.detached { KeyStore.clear("deepseek") }.value; refresh(); note = ok ? "已删除" : KeyStore.trouble } }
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
        case start = "开始使用", general = "通用", voice = "声音", apps = "应用", words = "词库与习惯", privacy = "隐私", cost = "花费"
        var id: String { rawValue }
        var icon: String { switch self { case .start: "checklist"; case .general: "gearshape"; case .voice: "waveform"; case .apps: "square.grid.2x2"; case .words: "character.book.closed"; case .privacy: "hand.raised"; case .cost: "yensign.circle" } }
    }
    var tall = 560.0
    /// Closes the window and starts listening.
    var begin: () -> Void = {}
    @State var page = Page.start
    @StateObject var m = SettingsModel()
    @StateObject var e = Enroller()
    @ObservedObject private var ears = EarStore.shared
    @State private var find = ""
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
                Text("Dive \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.caption).foregroundStyle(.tertiary).padding(.leading, 9)
            }
            .padding(10).frame(width: 164).background(.quaternary.opacity(0.35))
            Divider()
            Form { content }.formStyle(.grouped).scrollContentBackground(.hidden).task(id: page) { if page == .apps { await m.list() } }
        }
        .frame(width: 680, height: tall)
        .onReceive(clock) { _ in m.refresh() }
    }
    @ViewBuilder private var hearing: some View {
        if let p = ears.progress {
            ProgressView(value: p) { Text("正在下载 \(EarModel.standard.title)，\(Int(p * 100))%") }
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
                    Text(ears.note.isEmpty ? "换成 \(EarModel.standard.title)，在这台 Mac 上识别，声音不会传出去。" : ears.note).foregroundStyle(.secondary)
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
                    Text(Profile.deepseek.name).tag("deepseek")
                    Text(m.otherName.isEmpty ? "自己的模型" : m.otherName).lineLimit(1).tag(Models.otherID)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.large)
                if m.brain == Models.otherID { other } else { deepseek }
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
            Section("热词库") {
                TextField("", text: $m.words, prompt: Text("你常说的词"), axis: .vertical).labelsHidden().lineLimit(2...5)
                Text("手动加的词，用顿号隔开。Dive 会按读音对照，纠正听写。").font(.caption).foregroundStyle(.secondary)
                TextField("", text: $m.fixes, prompt: Text("鸡魔=基模、腮信=微信"), axis: .vertical).labelsHidden().lineLimit(1...4)
                Text("听错的词=正确的词，每次听到都直接换掉。同一个词被纠正过两次，会自动加进来。").font(.caption).foregroundStyle(.secondary)
                if m.learned.isEmpty { Text("用过三次以上的词会出现在这里").foregroundStyle(.tertiary) } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(m.learned, id: \.self) { w in
                            Button { m.drop(w) } label: { HStack(spacing: 3) { Text(w).lineLimit(1); Image(systemName: "xmark").font(.system(size: 8)) }.padding(.horizontal, 8).padding(.vertical, 3).background(.quaternary, in: Capsule()) }.buttonStyle(.plain).help("删掉，不再收录")
                        }
                    }
                }
                Text("自动收录的常用词，只从对 Dive 说的话里收。删掉的不会再收。你装的应用和系统应用（\(m.apps) 个名字）已经自动收录，装了新的会跟着更新。词库只存在这台 Mac 上；分辨听错的词时，会把可能的写法随这句话发给你选的模型。").font(.caption).foregroundStyle(.secondary)
            }
            if !m.habits.isEmpty {
                Section("记住的习惯") {
                    ForEach(m.habits, id: \.self) { h in HStack { Text(h); Spacer(); Button { m.habits.removeAll { $0 == h }; Habits.set(m.habits) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary).help("不再这样做") } }
                    Text("你说过“以后都……”“默认……”的事。会随任务一起发给你选的模型。").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .privacy:
            Section("什么会发给 \(Models.name)") {
                Text("只有你下了指令，才会发目标窗口的截图和文字，还有开着的窗口和标签页的名字。做完就不再发，屏幕捕捉也会停掉。").fixedSize(horizontal: false, vertical: true)
                Text("分不清一句话是不是对它说的，只发那一句文字去判断；旁边一直在聊天时连这个也不发。").fixedSize(horizontal: false, vertical: true)
                Text("声音不上传，识别在这台 Mac 上完成。密码框出现时不发截图。").fixedSize(horizontal: false, vertical: true)
            }
            Section("哪些应用它能看") {
                Text("默认都能看，包括券商、支付和密码管理应用：让它操作哪个，那个窗口的截图和文字就会发给你选的模型。").fixedSize(horizontal: false, vertical: true)
                Button("选不给它看的应用") { page = .apps }
            }
        case .cost:
            Section("花费") {
                let t = Meter.today, a = Meter.month
                LabeledContent("今天", value: "\(t.n) 次请求，\(Meter.say(t.yuan))")
                LabeledContent("最近 30 天", value: "\(a.n) 次请求，\(Meter.say(a.yuan))")
                Picker("单个任务花到这么多就停下问我", selection: $m.taskLimit) { ForEach([0.5, 1, 2, 5, 10], id: \.self) { Text($0 < 1 ? "0.5 元" : "\(Int($0)) 元").tag($0) } }
                Text(Meter.unpriced > 0 ? "其中 \(Meter.unpriced) 次用的模型没填价格，没算进金额。" : "金额按模型返回的用量估算，以它的账单为准。").foregroundStyle(.secondary)
            }
            // DeepSeek's prices are known. Any other model's are for the person to say.
            if !m.otherName.isEmpty {
                Section(m.otherName) {
                    LabeledContent("每百万字元多少元") {
                        HStack { TextField("", text: $m.inPrice, prompt: Text("输入")); TextField("", text: $m.outPrice, prompt: Text("输出")) }.labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).frame(width: 220)
                    }
                    if m.inPrice.isEmpty || m.outPrice.isEmpty { Text("没填价格就算不出它的花费，上面的花费上限对它也不起作用。").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                }
            }
        }
    }
    @ViewBuilder private var deepseek: some View {
        HStack {
            SecureField("", text: $m.key, prompt: Text(m.saved ? "密钥已保存，填新的可以替换" : "在这里粘贴 API Key")).labelsHidden().textFieldStyle(.roundedBorder).onSubmit(m.save)
            Button("保存", action: m.save).disabled(m.key.isEmpty || m.checking)
        }
        HStack {
            Text(m.note.isEmpty ? (m.saved ? "密钥已存在本机钥匙串" : "密钥只存在本机钥匙串") : m.note).foregroundStyle(.secondary)
            Spacer()
            if m.saved {
                Button("测试连接", action: m.test).disabled(m.checking)
                Button("删除密钥", action: m.forget).disabled(m.checking)
            }
        }
    }
    @ViewBuilder private var other: some View {
        LabeledContent("URL") { TextField("", text: $m.otherBase, prompt: Text("https://…")).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).frame(width: 340) }
        LabeledContent("API Key") { SecureField("", text: $m.otherKey, prompt: Text(m.otherSaved ? "已保存，填新的可以替换" : m.atHome ? "本机的模型可以不填" : "在这里粘贴")).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).frame(width: 340).onSubmit { m.setUp() } }
        LabeledContent("模型") {
            HStack {
                TextField("", text: $m.otherName, prompt: Text(m.offers.isEmpty ? "不知道就先空着" : "选一个，或直接写")).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).onSubmit { m.setUp() }
                if !m.offers.isEmpty { Menu("选择") { ForEach(m.offers, id: \.self) { x in Button(x) { m.setUp(x) } } }.fixedSize() }
            }
            .frame(width: 340)
        }
        HStack {
            Text(m.otherNote.isEmpty ? "API Key 只存在本机钥匙串" : m.otherNote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("保存并试一下") { m.setUp() }.disabled(m.checking || m.otherBase.isEmpty || m.otherKey.isEmpty && !m.otherSaved && !m.atHome)
            if m.otherSaved { Button("删除", action: m.forgetOther).disabled(m.checking) }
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
