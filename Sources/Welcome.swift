import AppKit
import SwiftUI

/// What a new person sees while the speech model is on its way: what it is, where it comes from, and that nobody has to wait for it.
/// Then, on a screen of its own, how to be heard well. Shown once.
struct Welcome: View {
    /// Not for a Mac that has the model, or was given it with the installer, nor for somebody who has said no to it.
    @MainActor static var due: Bool { !Prefs.earTold && Prefs.betterEar && !Prefs.earDeclined && EarStore.shared.installed == nil && EarModel.standard.packed == nil }
    static let teal = Color(red: 0.06, green: 0.55, blue: 0.53)

    @State var second = false
    var close: () -> Void = {}
    @ObservedObject private var ears = EarStore.shared
    @ObservedObject private var ear = Dictation.shared
    private var here: Bool { ears.installed != nil }

    private var title: String {
        if second { return "这样说，听得更准" }
        if here { return "准备好了，开口就行" }
        switch ears.held { case .metered: return "要现在下载语音识别吗？"; case .offline: return "连上网，就会自己准备好"; case nil: return "正在准备语音识别" }
    }
    private var what: String {
        let m = EarModel.standard
        return "这是阿里的千问语音识别模型 \(m.title)，用来把你说的话听得更准。" + (here ? "已经装好了。" : "一共 \(m.gigabytes)，只下这一次。") + (ears.held == .metered ? "现在连的是手机热点这类按流量算的网，所以没有自己开始。" : "")
    }
    private func line(_ icon: String, _ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(Self.teal).frame(width: 28).accessibilityHidden(true)
            Text(s).font(.system(size: 17)).fixedSize(horizontal: false, vertical: true)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 36, weight: .bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if second { tips } else { model }
            Spacer(minLength: 28)
            HStack(spacing: 12) {
                Spacer()
                if second { big("知道了") { close() } }
                else if here { big("下一步") { second = true } }
                else {
                    Button("先不下") { ears.pause(); second = true }.controlSize(.extraLarge)
                    if ears.held == .metered { big("现在下载") { ears.fetch(.standard); second = true } } else { big("后台下载") { second = true } }
                }
            }
        }
        .padding(.horizontal, 44).padding(.top, 56).padding(.bottom, 32)
        .frame(width: 640, height: 480, alignment: .topLeading)
    }
    private func big(_ s: String, _ go: @escaping () -> Void) -> some View { Button(s, action: go).buttonStyle(.borderedProminent).tint(Self.teal).controlSize(.extraLarge).keyboardShortcut(.defaultAction) }
    @ViewBuilder private var model: some View {
        Text(what).font(.system(size: 17)).foregroundStyle(.secondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
        if let p = ears.progress {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: p).tint(Self.teal)
                Text("\(Int(p * 100))%" + ears.from).font(.system(size: 15, weight: .medium)).monospacedDigit()
            }
            .padding(.top, 24)
        } else if !here, !ears.note.isEmpty { Text(ears.note).font(.system(size: 15, weight: .medium)).padding(.top, 24) }
        VStack(alignment: .leading, spacing: 16) {
            line("mic", here ? "说话就用它来听，不用再设置" : ear.missing ? "系统的中文听写也在装，装好就能说话，现在可以先打字" : "不用等，现在就能说话，先用系统自带的听写")
            line("lock", "只在这台 Mac 上识别，声音不会传出去")
            line("trash", "不想要了，在“设置 → 声音”里可以删掉")
        }
        .padding(.top, 30)
    }
    private var tips: some View {
        VStack(alignment: .leading, spacing: 22) {
            line("person.wave.2", "在“设置 → 声音”里录一段声音，之后只听你的")
            line("headphones", "放视频、开会时戴上耳机，免得把别人的话当成你说的")
            line("character.book.closed", "常说的人名和专有名词，加进“设置 → 词库与习惯”")
            if ProcessInfo.processInfo.physicalMemory <= 8 << 30 { line("memorychip", "这台 Mac 内存不多，觉得卡就在设置里换回系统自带的听写") }
        }
        .padding(.top, 34)
    }
    @MainActor static func window(_ v: Welcome) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "欢迎使用 Dive"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.isReleasedWhenClosed = false
        let h = FirstClickView(rootView: v); h.safeAreaRegions = []; w.contentView = h; w.center(); return w
    }
}
