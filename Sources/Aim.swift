import Foundation

/// Decides whether a sentence is meant for Dive at all, before it can start, change or interrupt anything.
@MainActor final class Aim: Judge {
    enum Kind: Equatable { case task, chat, unsure }
    /// Only what was said to Dive. Talk between other people is neither kept nor sent along.
    private var said: [(at: Double, s: String)] = []
    private var asked: (key: String, run: Task<Bool, Never>)?
    /// What Dive is doing or has just asked; the same words mean different things in different moments.
    var situation: () -> String = { "" }

    private nonisolated static let lead = ["我想让你", "我要你", "我需要你", "你现在", "现在", "麻烦你", "麻烦", "能不能", "可不可以", "可以", "帮我", "帮忙", "给我", "替我", "请", "你", "那", "然后", "接着", "就", "再", "先", "来", "去", "开始", "直接", "顺便", "也", "能", "我想"]
    private nonisolated static let asks: Set<String> = ["我想让你", "我要你", "我需要你", "麻烦你", "麻烦", "帮我", "帮忙", "给我", "替我", "请"]
    /// Things only a computer is told to do.
    private nonisolated static let sure = ["打开", "启动", "连击", "关闭", "关掉", "点击", "点一下", "点开", "双击", "右键", "搜索", "搜一下", "搜一搜", "切换到", "切换", "切到", "切回", "滚动", "往下滑", "往下滚", "往上滑", "往上滚", "向下滑", "向下滚", "输入", "播放", "暂停播放", "新建", "复制", "粘贴", "截图", "截个图", "放大", "缩小", "全屏", "最小化", "刷新", "下载", "翻译", "总结", "调研", "全选", "撤销", "调高音量", "调低音量", "静音"]
    /// Everyday words that count only when asked for: "帮我找", "给我写".
    private nonisolated static let soft = ["找", "查", "写", "画", "玩", "发", "算", "看看这个", "看一下", "整理", "列", "填", "订", "放", "读", "念", "做", "改", "删", "保存", "对比", "统计", "收集", "选", "挑", "回复", "提醒", "设置", "调"]
    /// Complete commands in themselves, short as they are.
    private nonisolated static let whole: Set<String> = ["返回", "后退", "保存", "撤销", "刷新", "全屏", "继续", "截图", "复制", "粘贴", "全选", "往下", "往上", "往下滚", "往上滚", "下一页", "上一页", "再来", "再来一下", "再来一次", "再来一点", "再多一点", "继续滚", "过头了", "滚过头了", "往回一点"]
    private nonisolated static let wake = ["dive", "戴夫", "代夫", "黛芙", "带夫"]

    /// What can be told from the words alone. Anything else is weighed by the model with the situation in view.
    /// Only the opening clause counts: "我跟他说，打开那个文件" is about somebody else.
    nonisolated static func rule(_ raw: String, busy: Bool = false) -> Kind {
        let s = Talk.clean(raw), f = s.folded
        if wake.contains(where: { f.hasPrefix($0) }) || Job.wantsResume(s) { return .task }
        let parts = s.split(whereSeparator: { "，。；！？,;!?".contains($0) }).map { String($0).trimmingCharacters(in: .whitespaces) }
        if let first = parts.first(where: { $0.folded.count > 2 }) ?? parts.first {
            var t = first, wanted = false, moved = true
            while moved {
                moved = false
                for l in lead where t.hasPrefix(l) && t.count > l.count {
                    t = String(t.dropFirst(l.count)).trimmingCharacters(in: .whitespaces); wanted = wanted || asks.contains(l); moved = true; break
                }
            }
            if sure.contains(where: { t.hasPrefix($0) }) || whole.contains(t.folded) { return .task }
            if wanted && soft.contains(where: { t.hasPrefix($0) }) { return .task }
            if t.range(of: "^把.{1,24}?(打开|关掉|关了|关闭|删掉|删了|发给|发到|改成|放大|缩小|移到|拖到|复制|翻译|总结|填|保存|存到|调)", options: .regularExpression) != nil { return .task }
        }
        // A short word means something only while Dive is at work: "不对", "错了".
        if f.count <= 3, !busy, !["你好", "您好", "嗨", "在吗", "哈喽", "谢谢", "谢谢你"].contains(f) { return .chat }
        return .unsure
    }

    /// True when the sentence is for Dive. Asked during the pause, so the answer is usually there when the sentence ends.
    @discardableResult func weigh(_ s: String, during: String? = nil, at: Double) -> Task<Bool, Never> {
        let fact = beside(at), key = (during?.folded ?? "") + (fact.isEmpty ? "|" : "‖") + s.folded
        if let a = asked, a.key == key { return a.run }
        // A conversation nearby is left alone: nothing more of it is sent.
        if Wall.shared.chatting() { Trace.shared.log("chatting"); let no = Task { false }; asked = (key, no); return no }
        let now = nowMs(), before = said.suffix(5).filter { now - $0.at < 60_000 }.map { "\(Int((now - $0.at) / 1000)) 秒前：\($0.s.clipped(60))" }
        let ask = "\(situation())\n\(fact.isEmpty ? "" : fact + "\n")\(during.map { "主人正在对 Dive 说话，刚说到：\($0.clipped(160))\n下面是紧接着听到的，可能是他的后半句，也可能是旁边的人插话。\n" } ?? "")\(before.isEmpty ? "" : "主人最近对 Dive 说过：\n" + before.joined(separator: "\n") + "\n")这一句：\(s.clipped(300))"
        let run = Task { () -> Bool in
            let g = try? await Brain.shared.stream([Msg(role: "system", text: fact.isEmpty ? Brain.aim : rival), Msg(role: "user", text: ask)], think: false, why: .weigh) { _ in }
            Trace.shared.log("aim", ["ms": Int(nowMs() - now), "a": g?.text.clipped(20) ?? "没有回答", "len": s.count, "beside": !fact.isEmpty])
            let yes = g?.text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("做") ?? false
            Wall.shared.verdict(yes)
            return yes
        }
        asked = (key, run)
        return run
    }
    var rival = Brain.rival
    /// Which other apps began recording around the time a sentence was said.
    var beside: (Double) -> String = { Company.shared.fact($0) }
    func contested(_ at: Double) -> Bool { !beside(at).isEmpty }
    /// Dive was called by name.
    nonisolated static func called(_ s: String) -> Bool { let f = Talk.clean(s).folded; return wake.contains { f.hasPrefix($0) } }
    var voice: (Double) -> Who = { _ in .off }
    func speaker(since: Double) -> Who { voice(since) }
    func note(_ s: String) { said.append((nowMs(), s)); if said.count > 12 { said.removeFirst(6) }; asked = nil }
}
