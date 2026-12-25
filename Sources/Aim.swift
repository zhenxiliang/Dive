import Foundation

/// Decides whether a sentence is meant for Dive at all, before it can start, change or interrupt anything.
@MainActor final class Aim: Judge {
    enum Kind: Equatable { case task, chat, unsure }
    /// What was said to Dive.
    private var said: [(at: Double, s: String)] = []
    private var asked: (key: String, run: Task<Bool, Never>)?
    /// Heard, and not taken for a task at the time. What comes next may show that it was one, so it is kept in memory for a while.
    struct Past { let at: Double; let s: String; var judged = true }
    private(set) var open: [Past] = []
    private static let keep = 150_000.0
    /// Earlier sentences that turned out to belong to a later one, by that later one.
    private var carried: [String: [String]] = [:]
    /// The sentences each one was weighed against, and those that only go on with the message just sent.
    private var viewed: [String: [Double]] = [:], onward = Set<String>()
    /// Sentences that sounded like the beginning of a request.
    private var waits = Set<String>()
    private var later: Task<Void, Never>?
    /// Put off for later, not judged.
    private var put = Set<String>()
    func asked(_ s: String) -> Bool { !put.contains(s.folded) }
    /// A sentence that had to wait its turn to be judged was for Dive after all.
    var late: (String) -> Void = { _ in }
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
    private nonisolated static let wake = ["dive", "dev", "dave", "戴夫", "代夫", "黛芙", "带夫", "戴维", "代维", "呆夫"]

    /// What can be told from the words alone. Anything else is weighed by the model with the situation in view.
    /// Only the opening clause counts: "我跟他说，打开那个文件" is about somebody else.
    /// Something Dive drew is on the screen, so "擦掉" can only mean that.
    nonisolated(unsafe) static var drawn = false
    nonisolated static func rule(_ raw: String, busy: Bool = false) -> Kind {
        let s = Talk.clean(raw), f = s.folded
        if called(raw) || Job.wantsResume(s) || drawn && Quick.wipes(s) { return .task }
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
        let alone = during == nil && fact.isEmpty
        // In a room full of talk not every sentence is worth a request of its own. It is remembered, and judged together with the next ones.
        let pause = Wall.shared.ration()
        if pause > 0 { Trace.shared.log("chatting"); if alone { put.insert(s.folded); flush(after: pause) }; let no = Task { false }; asked = (key, no); return no }
        let now = nowMs(), before = said.suffix(5).filter { now - $0.at < 60_000 }.map { "\(Int((now - $0.at) / 1000)) 秒前：\($0.s.clipped(60))" }
        let past = alone ? recent(now, but: s) : []
        let ask = "\(situation())\n\(fact.isEmpty ? "" : fact + "\n")\(during.map { "主人正在对 Dive 说话，刚说到：\($0.clipped(160))\n下面是紧接着听到的，可能是他的后半句，也可能是旁边的人插话。\n" } ?? "")\(before.isEmpty ? "" : "主人最近对 Dive 说过：\n" + before.joined(separator: "\n") + "\n")\(past.isEmpty ? "" : "在这句之前听到、当时没当成任务的：\n" + past.enumerated().map { "\(Self.tags[$0.offset])（\(Int((now - $0.element.at) / 1000)) 秒前）\($0.element.s.clipped(120))" }.joined(separator: "\n") + "\n")\(alone ? "刚说的" : "这一句")：\(s.clipped(300))"
        let run = Task { () -> Bool in
            let g = try? await Brain.shared.stream([Msg(role: "system", text: alone ? follow : fact.isEmpty ? Brain.aim : rival), Msg(role: "user", text: ask)], think: false, why: .weigh) { _ in }
            Trace.shared.log("aim", ["ms": Int(nowMs() - now), "a": g?.text.clipped(20) ?? "没有回答", "len": s.count, "beside": !fact.isEmpty])
            let a = g?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", on = a.hasPrefix("接"), yes = on || a.hasPrefix("做") || a.hasPrefix("等") && Self.whole(s)
            if alone {
                var which = yes ? Self.picks(a).filter { $0 < past.count } : []
                // "跟妈妈说" and then the words themselves: they are for her, not for whoever was written to before.
                if yes, let l = past.indices.last, !which.contains(l), now - past[l].at < 12_000, Safety.opensMessage(past[l].s), !Safety.meansToSend(s), Self.rule(s) != .task { which.append(l) }
                carried[s.folded] = which.isEmpty ? nil : which.sorted().map { past[$0].s }
                // What was heard before was taken for a beginning. This goes on with it, so the beginning belongs to it.
                if on, let l = past.indices.last, !which.contains(l), now - past[l].at < 12_000, waits.contains(past[l].s.folded) { which.append(l); carried[s.folded] = which.sorted().map { past[$0].s } }
                viewed[s.folded] = past.map(\.at)
                if on { onward.insert(s.folded) } else { onward.remove(s.folded) }
                if a.hasPrefix("等"), !yes { waits.insert(s.folded) } else { waits.remove(s.folded) }
            }
            return yes
        }
        asked = (key, run)
        return run
    }
    /// Says both who it is for and what: there is nothing left to wait for.
    nonisolated static func whole(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " 。，、！？!?.,"))
        guard Safety.meansToSend(t), !Safety.opensMessage(t), let r = t.range(of: "(说|讲|告诉|通知|回复|转告|：|:).{4,}$", options: .regularExpression) else { return false }
        // "说我今天晚点到" is all there is to say; only after a few words does such an ending mean that something is missing.
        return !Talk.isDangling(t) || t.distance(from: r.lowerBound, to: r.upperBound) >= 6 && ["到", "在", "给", "去", "来", "要"].contains { t.hasSuffix($0) }
    }
    /// Letters, because the list is full of numbers already: how long ago each was said.
    private nonisolated static let tags = Array("ABCDEFGH")
    /// "做 B C" → [1, 2]
    nonisolated static func picks(_ a: String) -> [Int] { a.split(separator: "\n").first.map { l in tags.indices.filter { l.uppercased().contains(tags[$0]) } } ?? [] }
    /// It goes on with the message that has just been sent, to the same person.
    func goesOn(_ goal: String) -> Bool { let f = goal.folded; return onward.contains { f.hasSuffix($0) } }
    private func recent(_ now: Double, but s: String) -> [Past] { open.removeAll { now - $0.at > Self.keep }; return Array(open.filter { $0.s.folded != s.folded || now - $0.at > 3000 }.suffix(6)) }
    private func flush(after ms: Double) {
        guard later == nil else { return }
        later = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(ms + 50))
            guard let self, !Task.isCancelled else { return }
            self.later = nil
            // The newest one is asked about, with those before it in view.
            guard let last = self.open.last, !last.judged, nowMs() - last.at < 25_000 else { return }
            self.open.removeLast(); self.asked = nil; self.put = []
            Wall.shared.heard()
            if await self.weigh(last.s, during: nil, at: last.at).value { self.late(last.s) } else { self.open.append(Past(at: last.at, s: last.s)); self.open.sort { $0.at < $1.at } }
        }
    }

    // MARK: what was let go

    func missed(_ s: String, judged: Bool) {
        guard s.folded.count >= 2 else { return }
        open.append(Past(at: nowMs(), s: s, judged: judged)); if open.count > 10 { open.removeFirst(open.count - 10) }
    }
    /// The whole of a request that was said in pieces.
    func full(_ s: String) -> String {
        guard let l = carried[s.folded] else { return s }
        return (l + [s]).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ，。,.")) }.joined(separator: "。")
    }
    /// Something said a moment ago is still undecided, so a short "对，做吧" means something.
    var pending: Bool { open.last.map { nowMs() - $0.at < 25_000 } ?? false }
    func unclear(_ s: String) -> Bool { waits.contains(s.folded) }
    func forget() { open = []; put = []; carried = [:]; viewed = [:]; onward = []; waits = []; later?.cancel(); later = nil }
    /// For the one who acts: what was heard just before, in case the request leans on it.
    func overheard(_ goal: String) -> String {
        let now = nowMs(), l = open.filter { now - $0.at < 60_000 && !goal.contains($0.s.trimmingCharacters(in: CharacterSet(charactersIn: " ，。,."))) }.suffix(3)
        return l.isEmpty ? "" : "\n[在这之前听到的] " + l.map { "\(Int((now - $0.at) / 1000)) 秒前：\($0.s.clipped(80))" }.joined(separator: "；") + "（当时没当成是对你说的，可能是跟别人说话。只用来帮你听懂上面这句）"
    }
    /// Seconds ago and what was said, for tests.
    func recall(_ l: [(Double, String)]) { forget(); said = []; asked = nil; open = l.map { Past(at: nowMs() - $0.0 * 1000, s: $0.1) } }
    var follow = Brain.follow
    var rival = Brain.rival
    /// Which other apps began recording around the time a sentence was said.
    var beside: (Double) -> String = { Company.shared.fact($0) }
    func contested(_ at: Double) -> Bool { !beside(at).isEmpty }
    /// Dive was called by name.
    nonisolated static func called(_ s: String) -> Bool {
        let f = Talk.clean(s).folded
        // "developer" is not a call.
        return wake.contains { w in f.hasPrefix(w) && !(w.last!.isASCII && f.dropFirst(w.count).first.map { $0.isASCII && $0.isLetter } == true) }
    }
    var voice: (Double) -> Who = { _ in .off }
    func speaker(since: Double) -> Who { voice(since) }
    func note(_ s: String) {
        let was = carried.removeValue(forKey: s.folded) ?? [], seen = viewed.removeValue(forKey: s.folded) ?? []
        // Those that were in view when this was accepted have had their chance: either they are part of it or they were never meant.
        open.removeAll { was.contains($0.s) || $0.s.folded == s.folded || seen.contains($0.at) }
        onward = onward.filter { $0 == s.folded }; if viewed.count > 20 { viewed = [:] }
        said.append((nowMs(), (was + [s]).joined(separator: "，"))); if said.count > 12 { said.removeFirst(6) }; asked = nil
    }
}

extension Talk {
    /// Complete in itself and plainly for a computer: "打开计算器".
    static func isOrder(_ s: String) -> Bool { Aim.rule(s) == .task }
}
