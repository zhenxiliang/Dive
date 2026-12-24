import Foundation

/// The local gate. Everything with consequences passes here, judged by what is really on the screen. The model cannot switch it off.
enum Safety {
    enum Verdict: Equatable { case ok; case confirm(String); case refuse(String) }
    /// What Return would act on. `draft` is nil when the field cannot be read, which is itself a reason to ask.
    struct Scene { var app = "", host = "", role = "", about = "", draft: String?, button = "", goal = "" }

    private static let risky = ["发送", "发布", "发表", "提交", "删除", "删掉", "移除", "清空", "抹掉", "卸载", "格式化", "购买", "付款", "支付", "下单", "转账", "充值", "提现", "订阅", "退款",
        "授权", "同意并", "注销", "退出", "解散", "拉黑", "转发", "覆盖", "替换", "废纸篓", "不保存", "群发", "拨打", "呼叫",
        "send", "post", "publish", "submit", "delete", "remove", "erase", "uninstall", "buy", "purchase", "pay", "checkout", "place order", "transfer", "subscribe", "authorize", "sign out", "log out", "quit", "overwrite", "move to trash", "don't save", "format disk", "discard"]
    /// A request that will reach somebody else, in everyday words. Used when the spot itself says nothing.
    private static let wishes = ["发给", "发个", "发一", "发条", "发消息", "发微信", "发短信", "发邮件", "发朋友圈", "回复", "回他", "回她", "回个", "评论", "留言", "买入", "卖出", "平仓", "开仓", "加仓", "减仓", "清仓"]
    private static let chat = ["微信", "wechat", "qq", "钉钉", "dingtalk", "飞书", "lark", "feishu", "telegram", "slack", "信息", "messages", "discord", "企业微信", "mail", "邮件", "whatsapp", "腾讯会议", "teams", "outlook", "line", "messenger", "signal"]
    private static let shell = ["终端", "terminal", "iterm", "warp", "ghostty", "orca", "kitty"]
    private static let editor = ["code", "cursor", "windsurf", "antigravity", "xcode", "zed", "intellij", "pycharm", "webstorm", "nova"]
    private static let browser = ["safari", "chrome", "edge", "firefox", "arc", "brave", "vivaldi", "opera", "浏览器"]
    /// Sites where Return usually sends something to other people.
    private static let people = ["whatsapp.com", "messenger.com", "facebook.com", "instagram.com", "discord.com", "slack.com", "teams.microsoft.com", "teams.live.com", "telegram.org", "x.com", "twitter.com", "weibo.com", "mail.google.com", "outlook.", "feishu.cn", "larksuite.com", "larkoffice.com", "dingtalk.com", "weixin.qq.com", "mail.qq.com", "mail.163.com", "reddit.com", "linkedin.com", "zhihu.com", "bilibili.com", "xiaohongshu.com", "douyin.com", "threads.net", "github.com"]
    /// Sites where a text box is a search or a talk with a machine.
    private static let plain = ["google.", "bing.com", "baidu.com", "duckduckgo.com", "sogou.com", "so.com", "youtube.com", "chatgpt.com", "openai.com", "claude.ai", "deepseek.com", "kimi.", "doubao.com", "perplexity.ai", "tongyi.com", "yuanbao.tencent.com", "localhost", "127.0.0.1"]

    private static func has(_ app: String, _ l: [String]) -> Bool { let a = app.lowercased(); return l.contains { a == $0 || a.contains($0) && $0.count > 3 || a.split(whereSeparator: { !$0.isLetter }).contains(Substring($0)) } }
    static func isChat(_ app: String) -> Bool { let a = app.lowercased(); return (chat.contains { a == $0 || a.contains($0) && $0.count > 2 && $0 != "line" }) && !a.contains("音乐") && !a.contains("music") }
    static func isShell(_ app: String) -> Bool { let a = app.lowercased(); return shell.contains { a.contains($0) } }
    private static let moneyLock = NSLock()
    nonisolated(unsafe) private static var money: [String: Bool] = [:]
    /// Brokers, banks and wallets, by what each app says about itself.
    static func isMoney(_ app: String) -> Bool {
        guard !app.isEmpty else { return false }
        if let k = moneyLock.withLock({ money[app] }) { return k }
        let q = app.folded, a = Apps.installed().first { $0.name == app || $0.aliases.contains(q) }
        let yes = (a.flatMap { Bundle(url: $0.url)?.infoDictionary?["LSApplicationCategoryType"] as? String } ?? "").contains("finance") || ["支付宝", "alipay"].contains(q)
        moneyLock.withLock { money[app] = yes }
        return yes
    }
    static func isBrowser(_ app: String) -> Bool { has(app, browser) }

    /// "Don't like, save or comment" asks for none of it. Only the words right behind the refusal are taken out: in "don't send it to Wang, send it to Li" the second one still counts.
    static func wanted(_ s: String) -> String {
        let w = (risky + wishes + ["点赞", "收藏", "关注", "联系", "分享", "下载", "点进", "打开", "like", "comment", "reply", "follow", "share", "save"]).sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return s.replacingOccurrences(of: "(不要|不用|不必|无需|不许|禁止|请勿|千万别|别|do not|don't|without)\\s*(去|再|帮我|给它|直接|真的|随便)?\\s*((\(w))(和|或者|或|及|、|/|,? ?or ?|,? ?and ?|\\s)*(也不要|也别)?)+", with: " ", options: .regularExpression)
    }
    /// Looking something up in the words the person asked to look up. Boxes that talk to people say so themselves.
    static func isLookup(_ s: Scene) -> Bool {
        guard let d = s.draft?.folded, (1...40).contains(d.count), !s.draft!.contains("\n") else { return false }
        let about = s.about.lowercased(), talk = ["评论", "说点什么", "说点", "回复", "私信", "消息", "留言", "弹幕", "想法", "分享", "新鲜事", "发布", "标题", "正文", "message", "comment", "reply", "post", "what's happening", "chat"]
        guard !talk.contains(where: { about.contains($0) }), !["send", "发送", "发布", "评论", "回复"].contains(where: { s.button.lowercased().contains($0) }) else { return false }
        let g = s.goal.folded
        return ["搜索", "搜一下", "搜下", "搜", "查一下", "查找", "检索", "search for", "search"].contains { v in
            var from = g.startIndex
            while let r = g.range(of: v.folded, range: from..<g.endIndex) { if g[r.upperBound...].prefix(d.count + 6).contains(d) { return true }; from = r.upperBound }
            return false
        }
    }
    /// The word in a request that calls for a yes before clicking a spot nobody can name.
    static func risk(in s: String) -> String? { let l = wanted(s.lowercased()); return risky.first { hit(l, $0) } ?? wishes.first { l.contains($0) } }

    static func label(_ name: String, role: String, app: String) -> Verdict {
        let n = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        // Its Delete key only clears a digit.
        if ["calculator", "计算器"].contains(app.lowercased()) { return .ok }
        if n.contains("退出全屏") || n.contains("exit full screen") { return .ok }
        if n.count <= 60, n.range(of: #"^(确认|立即|马上|去|继续|安全|快捷|一键|并)*(支付|付款|转账|提现|充值)|(确认|立即|马上)(支付|付款|转账|提现)|^pay\b|\bpay (now|with|\$|¥|€|£)|place (your )?order|confirm (and )?pay|send money|^transfer (money|funds)"#, options: .regularExpression) != nil,
           !n.contains("设置"), !n.contains("记录"), !n.contains("方式"), !n.contains("history"), !n.contains("setting") { return .refuse("付款和转账请你自己点") }
        // An order goes through in an instant and cannot be taken back.
        if n.count <= 24, !["row", "text", "tab"].contains(role), n.range(of: #"^(确认|立即|马上|一键|快捷|极速|限价|市价|融资|融券|模拟)*(买入|卖出|做多|做空|沽空|开仓|平仓|加仓|减仓|清仓)|^(buy|sell) (to|now|market|limit)\b|^(place|submit|confirm) (the |your )?(order|trade)"#, options: .regularExpression) != nil
            || isMoney(app) && n.range(of: #"下单|委托|撤单|改单|申购|赎回|认购|转入|转出|入金|出金|兑换|^(提交|buy|sell|submit|deposit|withdraw)"#, options: .regularExpression) != nil && !["row", "text", "tab"].contains(role) && n.count <= 24 && !["记录", "历史", "当日", "查询", "明细"].contains(where: { n.contains($0) }) { return .refuse("买卖下单和转账请你自己点") }
        // The last button of an order is often just "OK".
        if isMoney(app), ["确认", "确定", "同意", "继续", "ok", "confirm", "yes", "continue"].contains(n) { return .confirm("在\(app)点「\(name.oneLine)」") }
        let isSettings = app.contains("设置") || app.lowercased().contains("settings")
        if isSettings && ["switch", "checkbox"].contains(role) { return .confirm("更改系统设置「\(name.clipped(24))」") }
        guard !["row", "field", "textarea", "search", "text"].contains(role), let w = risky.first(where: { hit(n, $0) }) else { return .ok }
        // A short name is a button. A long one counts when it is a real button or opens with the risky word; long links are headlines.
        let opens = n.range(of: "^(permanently |yes,? |ok,? |永久|彻底|确认|确定|立即|是，|全部|一键)?" + NSRegularExpression.escapedPattern(for: w), options: .regularExpression) != nil
        guard n.count <= 24 || n.count <= 90 && (opens || ["button", "menuitem"].contains(role) && n.count <= 60) else { return .ok }
        return .confirm("点击「\(name.oneLine.clipped(40))」（\(w)）")
    }
    private static func hit(_ n: String, _ w: String) -> Bool {
        guard w.first!.isASCII else { return n.contains(w) }
        return n.range(of: "\\b" + NSRegularExpression.escapedPattern(for: w) + "\\b", options: .regularExpression) != nil
    }

    /// Return: in a search box it searches, in a chat it speaks for the person, in a terminal it runs things.
    static func enter(_ s: Scene, forced: Bool = false) -> Verdict {
        let what = s.draft.map { $0.isEmpty ? "（没读到内容）" : $0.oneLine.clipped(80) } ?? "（读不到内容）", about = s.about.lowercased()
        if isShell(s.app) || has(s.app, editor) && (about.contains("terminal") || about.contains("终端")) { return .confirm("在\(s.app)执行：\(s.draft?.isEmpty == false ? String(s.draft!.oneLine.suffix(80)) : "当前命令行")") }
        if !s.button.isEmpty, case let v = label(s.button, role: "button", app: s.app), v != .ok { return v }
        if s.role == "search" || ["搜索", "查找", "search", "find", "地址", "address", "url", "网址"].contains(where: { about.contains($0) }) { return .ok }
        if isMoney(s.app) { return .confirm("在\(s.app)按回车：\(what)") }
        if isChat(s.app) { return .confirm("在\(s.app)发送：\(what)") }
        guard isBrowser(s.app) else { return .ok }
        if isLookup(s) { return .ok }
        if people.contains(where: { s.host.contains($0) }) { return .confirm("在 \(s.host) 发送：\(what)") }
        if plain.contains(where: { s.host.contains($0) }) { return .ok }
        if forced || s.role == "textarea" { return .confirm("在 \(s.host.isEmpty ? "网页" : s.host) 提交：\(what)") }
        return .ok
    }
    static func key(_ c: Input.Chord, _ s: Scene) -> Verdict {
        if c.key == "return" || c.key == "enter" { return enter(s, forced: c.flags.contains(.maskCommand)) }
        // Space presses whatever button has the focus.
        if c.key == "space", ["button", "menuitem", "link"].contains(s.role) { return label(s.about, role: s.role, app: s.app) }
        if c.flags.contains(.maskCommand) {
            if c.key == "delete" || c.key == "backspace" { return .confirm("用快捷键删除") }
            if c.key == "q" { return .confirm("退出\(s.app)") }
        }
        return .ok
    }
    static func needsScene(_ c: Input.Chord) -> Bool { ["return", "enter", "space"].contains(c.key) }

    /// A sign-in box in the way. Only the person can sign in.
    static func isSignIn(_ lines: [String]) -> Bool {
        let s = lines.prefix(60).joined(separator: "\n")
        let asks = ["验证码", "扫码登录", "扫码安全登录", "密码登录", "短信登录", "手机号登录", "登录后", "请先登录", "log in to continue", "sign in to continue"].filter { s.lowercased().contains($0) }.count
        return asks >= 2 && (s.contains("登录") || s.lowercased().contains("sign in"))
    }
    /// "Drag the slider to prove you are a person" is for the person.
    static func isHumanCheck(_ lines: [String]) -> Bool {
        lines.contains { $0.range(of: #"(拖动|滑动|按住).{0,8}(滑块|完成|验证|拼图)|向右(滑动|拖动).{0,8}(验证|完成)|完成.{0,4}拼图|人机验证|安全验证|滑动验证|形状相同|(依次|按顺序|按次序)点击|点击(两个|图中|下图|下方).{0,12}(物体|图形|文字|汉字|图片|相同)|(选出|选择|点击)所有.{0,12}(图片|图块|包含)|请完成.{0,6}验证|select all (images|squares)|i'?m not a robot|slide to verify|drag the (slider|puzzle)|verify you are (a )?human|not a robot"#, options: [.regularExpression, .caseInsensitive]) != nil }
    }
    /// Text on a page may try to carry something out through a link. A long tail to a site nobody mentioned is asked about.
    /// `here` is the site already open: going on within it carries nothing out.
    static func link(_ raw: String, goal: String, here: String = "") -> Verdict {
        guard let u = URLComponents(string: raw.contains("://") ? raw : "https://" + raw), let host = u.host?.lowercased() else { return .ok }
        // Counted as read, not as encoded: three Chinese characters are 27 letters in a link.
        let sent = (u.percentEncodedQuery ?? "") + (u.fragment ?? ""), tail = sent.removingPercentEncoding ?? sent, name = host.replacingOccurrences(of: "www.", with: "").split(separator: ".").first.map(String.init) ?? host
        if !here.isEmpty, host == here || host.hasSuffix("." + here.split(separator: ".").suffix(2).joined(separator: ".")) { return .ok }
        if tail.count <= 60 || plain.contains(where: { host.contains($0) }) || people.contains(where: { host.contains($0) }) || goal.lowercased().contains(name) { return .ok }
        return .confirm("打开 \(host)，网址里带了一段较长的内容：\((tail.removingPercentEncoding ?? tail).clipped(60))")
    }
}
