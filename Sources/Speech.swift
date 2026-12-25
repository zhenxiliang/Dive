import Foundation

/// Local judgement about spoken text: what is only noise, what must stop a task at once, and what sounds unfinished.
enum Talk {
    private static let noise: Set<String> = ["嗯", "哦", "噢", "啊", "呃", "额", "诶", "欸", "唉", "哎", "哈", "哈哈", "哈哈哈", "嘿", "呵", "我操", "卧槽", "我靠", "操", "牛逼", "牛", "厉害", "不错", "对呀", "对啊", "是的", "是的是的", "嗯嗯",
        "好家伙", "天哪", "妈呀", "然后", "就是", "那个", "这个", "你", "我", "他", "你你", "太牛逼了", "真的假的", "可以可以", "哇", "哇塞"]
    private static let fill = "嗯哦噢啊呃额诶欸唉哎呀吧嘛呢哈"

    /// Tidies recogniser spacing and drops leading hesitation: "哦 ，现在你打开微信" → "现在你打开微信".
    static func clean(_ raw: String) -> String {
        let s = Hotwords.fix(raw)
        var t = s.replacingOccurrences(of: #"\s+([，。？！、,.?!])"#, with: "$1", options: .regularExpression)
        while let m = t.range(of: "^[\(fill)]+[，。、,\\s]+", options: .regularExpression) { t.removeSubrange(m) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func isNoise(_ s: String) -> Bool {
        let f = s.folded
        if f.isEmpty || noise.contains(f) || noise.contains(String(f.drop { fill.contains($0) })) { return true }
        return f.allSatisfy { fill.contains($0) } || Set(f).count <= 2 && f.count >= 2 && f.allSatisfy { "我操你他嗯啊哦".contains($0) }
    }
    /// Corrections must cut into a running task at once; anything else can wait for the next look.
    static func isCorrection(_ s: String) -> Bool {
        let f = s.folded
        return ["不对", "不是", "错了", "别", "不要", "停", "改成", "换成", "取消", "算了", "等一下", "等等", "先不", "重新"].contains { f.hasPrefix($0) || f.count <= 12 && f.contains($0) }
    }
    /// Dictating words to be put down as they are: people think about them while they speak.
    static func isDictating(_ s: String) -> Bool { s.range(of: "(写|输入|打字|打上|填|回)(上|下|入|进去|一句|一段|一行)?[，, ]*[：:“\"「]", options: .regularExpression) != nil }
    /// "好，这些任务先停下吧", "都别做了": calls off what is being done, in more words than one. Naming anything else, such as the music, is a request.
    static func callsOff(_ s: String) -> Bool {
        let c = s.split(whereSeparator: { "，。；、！？,;.!? ".contains($0) }).map { String($0).folded }.filter { !$0.isEmpty }
        guard let last = c.last else { return false }
        let what = "(这个|这些|那个|那些|刚才的?|所有的?|全部的?|手上的?)*(任务|事情|事儿?|活儿?)?"
        return last.range(of: "^(好|好的|行|嗯|那|你|就|先|都|全|给我|快|赶紧|把|这样)*\(what)(先|都|全|全部|给我|赶紧|快)*(停|停下|停下来|停一下|停止|停了|停掉|别做|别弄|别搞|不做|不弄|不要做|不要弄|不用做|不用弄|取消|取消掉|打住)(了|吧|啊|呀|一下|它|掉)*$", options: .regularExpression) != nil
    }
    /// The sentence stops where people pause to think, so give them longer.
    static func isDangling(_ s: String) -> Bool {
        // What is to be written down comes back in quotes, whether it is finished or not.
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " 。，、？！,.?!“”\"「」『』：:"))
        if s.hasSuffix("，") || s.hasSuffix("、") { return true }
        let tails = ["那个", "这个", "然后", "就是", "比如说", "比如", "的话", "如果", "因为", "所以", "但是", "还有", "以及", "一个", "里面", "上面", "现在", "你在", "帮我", "给我", "我想", "我要", "呃", "嗯", "在", "把", "给", "和", "跟", "的", "用", "从", "到", "让", "是", "对", "向", "说", "说一下", "说一声", "告诉他", "告诉她", "发消息", "发条消息", "发个消息", "发信息", "发条信息", "发个信息", "内容是", "就说", "回复", "或者", "你你"]
        // A verb still waiting for its object.
        if ["点击", "双击", "打开", "启动", "关闭", "关掉", "搜索", "搜一下", "输入", "切换到", "切到", "点一下", "找一下", "查一下", "算一下", "算一", "最后点", "接着点", "再点", "然后点", "发给", "找到", "把"].contains(where: { t.hasSuffix($0) }) {
            // "把声音关掉" has named its object already.
            if let b = t.range(of: "把", options: .backwards), ["打开", "启动", "关闭", "关掉"].contains(where: { t.hasSuffix($0) && t.distance(from: b.upperBound, to: t.endIndex) >= $0.count + 2 }) { return false }
            return true
        }
        return t.isEmpty || tails.contains { t.hasSuffix($0) }
    }
    /// The part of an unfinished sentence that already stands on its own: a clause the person has moved on from.
    static func step(_ s: String) -> String? {
        let c = Array(s)
        var best: Int?
        for i in 0..<c.count {
            let rest = String(c[i...])
            let mark = "，。；！？,;!?".contains(c[i]), link = i > 0 && ["然后", "接着再", "接着帮", "之后再", "并且", "再帮我"].contains { rest.hasPrefix($0) }
            guard mark || link else { continue }
            // Something must follow, otherwise the clause itself may still be growing.
            if String(c[(mark ? i + 1 : i)...]).folded.count >= 2 { best = i }
        }
        guard let b = best else { return nil }
        let t = String(c[..<b]).trimmingCharacters(in: .whitespaces)
        if t.folded.count < 4 || isDangling(t) || ["如果", "要是", "假如", "除非", "等到", "的时候", "不要", "别"].contains(where: { t.contains($0) }) { return nil }
        return t
    }
    /// What follows `head` in `s`, matched without regard to spaces and punctuation, which the recogniser adds and drops freely.
    static func after(_ head: String, in s: String) -> String? {
        var want = Substring(head.folded), i = s.startIndex
        while !want.isEmpty {
            guard i < s.endIndex else { return nil }
            let c = String(s[i]).folded
            guard want.hasPrefix(c) else { return nil }
            want = want.dropFirst(c.count); i = s.index(after: i)
        }
        return String(s[i...]).trimmingCharacters(in: CharacterSet(charactersIn: " ，。；、！？,;.!?"))
    }
    /// The first clause that says something.
    static func opening(_ s: String) -> String {
        var i = s.startIndex
        while i < s.endIndex {
            if "，。；！？,;!?".contains(s[i]) || ["然后", "接着再", "接着帮", "之后再", "并且", "再帮我"].contains(where: { s[i...].hasPrefix($0) }), String(s[..<i]).folded.count >= 4 { return String(s[..<i]).trimmingCharacters(in: .whitespaces) }
            i = s.index(after: i)
        }
        return s
    }
}
