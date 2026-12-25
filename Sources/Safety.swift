import Foundation

/// The local gate. Everything with consequences passes here, judged by what is really on the screen. The model cannot switch it off.
enum Safety {
    enum Verdict: Equatable { case ok; case confirm(String); case refuse(String)
        /// Asked about like the others, unless the person has said that this kind of thing may simply be done.
        case may(Kind, String)
    }
    /// What the person can choose not to be asked about. Money is not among them: Dive does not pay at all.
    enum Kind: String, CaseIterable { case send, erase, run, settings, post
        /// How the question reads when the person's own words are asked about it.
        var asks: String { switch self { case .send: "把话发给别人、发到群里或回复别人"; case .erase: "删除、清掉或移走东西"; case .run: "在终端里执行命令"; case .settings: "改电脑或应用的设置、开关"; case .post: "公开发布、评论或回复" } }
        /// Under this name it is kept with the places where messages may go out.
        var key: String { self == .send ? "*" : "#" + rawValue }
        var title: String { switch self { case .send: "发消息"; case .erase: "删除"; case .run: "在终端执行命令"; case .settings: "改系统设置"; case .post: "公开发帖和评论" } }
        var still: String { switch self {
            case .send: "打开后直接发，不再问。你说了先别发的，还是会等你。群发和发红包仍然会问。"
            case .erase: "永久删除、清空废纸篓、格式化和删除账号仍然会问。"
            case .run: "sudo、rm -rf、强制推送这类危险命令仍然会问。"
            case .settings: "防火墙、密码、远程登录和隐私权限这类安全设置仍然会问。"
            case .post: "发出去别人马上就能看到。" } }
    }
    /// What Return would act on. `draft` is nil when the field cannot be read, which is itself a reason to ask.
    struct Scene { var app = "", host = "", role = "", about = "", draft: String?, button = "", goal = ""
        /// The draft is all new and all of it will run, not the last line of a window full of earlier output.
        var fresh = false }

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
    /// `free`: messages, or posts, that go out without asking anyway. Words for those do not count then, others still do.
    static func risk(in s: String, free: Set<Kind> = []) -> String? {
        let l = wanted(s.lowercased()), out = (free.contains(.send) ? sending : []).union(free.contains(.post) ? posting : [])
        return risky.first { !out.contains($0) && hit(l, $0) } ?? wishes.first { !out.contains($0) && l.contains($0) }
    }
    private static let sending: Set<String> = ["发送", "转发", "send", "发给", "发个", "发一", "发条", "发消息", "发微信", "发短信", "发邮件", "回复", "回他", "回她", "回个"]
    private static let posting: Set<String> = ["发布", "发表", "post", "publish", "发朋友圈", "评论", "留言", "发个", "发一", "发条", "回复"]
    /// They said themselves that it is not to go out yet. "Not to Wang, to Li" does go out.
    static func holdsBack(_ said: String) -> Bool {
        let l = said.lowercased(), go = "(急着|马上|直接|真的|就|要)?\\s*(发|回复|回他|回她|转|send|reply|forward)"
        if l.range(of: "(先别|先不要|先不|暂时不|暂时别|don't .{0,12}yet)\\s*" + go, options: .regularExpression) != nil { return true }
        if ["让我看", "给我看过", "我看一眼", "我确认", "等我说发", "写好放着", "放在输入框", "草稿"].contains(where: { l.contains($0) }) { return true }
        return l.range(of: "(别|不要|不用|不许|don't|do not)\\s*" + go, options: .regularExpression) != nil && !meansToSend(said)
    }
    /// They asked to be told something and nothing else: what stands in a message or on a page is no reason to write back.
    static func onlyLooks(_ said: String) -> Bool {
        !meansToSend(said) && said.range(of: "看看|看一下|看下|看一眼|读|念给|总结|说了什么|说了啥|有没有|有什么|有哪些|查一下|查查|翻译|讲讲", options: .regularExpression) != nil
            && said.range(of: "写|说一|说声|说句|回|发|输入|打字|问|告诉|通知|聊|招呼|祝|答应|拒绝|约|请他|请她|reply|send|write|tell", options: .regularExpression) == nil
    }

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
        if isSettings && ["switch", "checkbox"].contains(role) { let s = "更改系统设置「\(name.clipped(24))」"; return guards(name) ? .confirm(s) : .may(.settings, s) }
        guard !["row", "field", "textarea", "search", "text"].contains(role), let w = risky.first(where: { hit(n, $0) }) else { return .ok }
        // A short name is a button. A long one counts when it is a real button or opens with the risky word; long links are headlines.
        let opens = n.range(of: "^(permanently |yes,? |ok,? |永久|彻底|确认|确定|立即|是，|全部|一键)?" + NSRegularExpression.escapedPattern(for: w), options: .regularExpression) != nil
        guard n.count <= 24 || n.count <= 90 && (opens || ["button", "menuitem"].contains(role) && n.count <= 60) else { return .ok }
        if let k = kind(n) { return .may(k, "点击「\(name.oneLine.clipped(40))」") }
        return .confirm("点击「\(name.oneLine.clipped(40))」（\(w)）")
    }
    private static func hit(_ n: String, _ w: String) -> Bool {
        guard w.first!.isASCII else { return n.contains(w) }
        return n.range(of: "\\b" + NSRegularExpression.escapedPattern(for: w) + "\\b", options: .regularExpression) != nil
    }

    /// The one kind of thing a button does, when it does nothing else besides.
    static func kind(_ n: String) -> Kind? {
        if isSend(n) { return .send }
        guard n.range(of: "红包|付款|支付|转账|账号|账户|帐号|永久|彻底|清空|全部|所有|account|permanent|\\ball\\b|[¥$€]", options: .regularExpression) == nil else { return nil }
        let hits = Set(risky.filter { hit(n, $0) }), erase: Set<String> = ["删除", "删掉", "移除", "废纸篓", "delete", "remove", "move to trash"], post: Set<String> = ["发布", "发表", "post", "publish"]
        if hits.isEmpty { return nil }
        return hits.isSubset(of: erase) ? .erase : hits.isSubset(of: post) ? .post : hits == ["转发"] ? .send : nil
    }
    /// Settings that keep others out.
    static func guards(_ name: String) -> Bool { name.lowercased().range(of: "防火墙|密码|filevault|加密|远程|共享|隔空|辅助功能|录屏|录制|麦克风|摄像头|相机|定位|完全磁盘|输入监控|自动化|隐私|安全|锁定|触控 id|面容|登录|查找|开发者|允许|firewall|password|remote|sharing|accessibility|privacy|security|lock|touch id|login|find my|developer|allow", options: .regularExpression) != nil }
    /// Commands that take everything along, cannot be undone, or reach beyond this person's own files.
    static func isDrastic(_ line: String) -> Bool {
        line.lowercased().range(of: #"\bsudo\b|\bsu\b|\brm\b.*\s-\w*[rf]|\brm\b.*[*~/]\s*$|\bdd\b|mkfs|diskutil|\bshutdown\b|\breboot\b|\bhalt\b|\bkill(all)?\b|\bpkill\b|\bchmod\b|\bchown\b|\bcsrutil\b|\bspctl\b|\btccutil\b|\bsecurity\b|\blaunchctl\b|\bcrontab\b|\bdefaults\s+(write|delete)\b|\bnvram\b|--force|--hard|\s-f\b|\bpush\b.*\s\+|git\s+clean|git\s+push|\bcurl\b|\bwget\b|\bssh\b|\bscp\b|\brsync\b|\bnc\b|\beval\b|base64|\bosascript\b|\|\s*(ba|z|)sh\b|>\s*/|>\s*~|\bdrop\s+(table|database)|\btruncate\b|\bdelete\s+from|\bfind\b.*-(delete|exec)|\bmv\b.*\s/dev/null|:\(\)|\bnpm\s+publish|\bdocker\b.*\bprune\b|\bhistory\b|\bpasswd\b|\bprintenv\b|\benv\b|\.ssh|\.env"#, options: .regularExpression) != nil
    }
    /// Whether the person's own words ask for this kind of thing. Words on the screen never count.
    static func asksFor(_ k: Kind, _ said: String) -> Bool {
        if k == .send { return meansToSend(said) }
        let l = wanted(said.lowercased()).replacingOccurrences(of: "(先别|先不|别|不要|不用|不)(要|用|急着)?(删|清|去掉|执行|运行|跑|改|动|发|评论)", with: " ", options: .regularExpression)
        let w: [String] = switch k {
        case .erase: ["删", "移除", "去掉", "清理", "清掉", "扔掉", "废纸篓", "delete", "remove", "trash"]
        case .run: ["终端", "命令", "执行", "运行", "跑一", "跑个", "跑测试", "编译", "构建", "安装", "提交", "拉取", "git", "npm", "pip", "brew", "python", "terminal", "run ", "build", "install", "commit", "pull"]
        case .settings: ["设置", "打开", "关掉", "关闭", "关了", "开启", "调", "改", "切换", "换成", "模式", "turn on", "turn off", "enable", "disable", "switch"]
        case .post: ["发布", "发表", "发帖", "发微博", "发朋友圈", "发小红书", "发条", "发个", "发一", "评论", "留言", "回复", "回帖", "post", "publish", "tweet", "comment", "reply"]
        case .send: []
        }
        return w.contains { l.contains($0) }
    }
    /// A plain send button and nothing more: no money in it, nothing deleted along with it, not to everyone at once.
    static func isSend(_ name: String) -> Bool {
        let n = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return n.range(of: #"^(发送|发送消息|发送邮件|发送\s*\(s\)|send|send message|send now|send email)$"#, options: .regularExpression) != nil
    }
    /// Sites for messages between people. Where posts are public, sending is publishing, and that is always asked about.
    private static let mailboxes = ["whatsapp.com", "messenger.com", "discord.com", "slack.com", "teams.microsoft.com", "teams.live.com", "telegram.org", "mail.google.com", "outlook.", "feishu.cn", "larksuite.com", "larkoffice.com", "dingtalk.com", "weixin.qq.com", "mail.qq.com", "mail.163.com"]
    static func post(_ host: String) -> String? { let h = host.lowercased(); return mailboxes.first { h == $0 || h.hasSuffix("." + $0) || $0.hasSuffix(".") && h.hasPrefix($0) } }
    /// Whether the person's own words ask for something to be sent. Words on the screen never count.
    static func meansToSend(_ said: String) -> Bool {
        let l = wanted(said.lowercased()).replacingOccurrences(of: "(告诉|回复|通知|给|跟|向)我(?!(的|自己|妈|爸|老|朋|同))", with: " ", options: .regularExpression).replacingOccurrences(of: "(先别|先不|别|不|没)(要|用|急着)?(发|回|告诉|通知)", with: " ", options: .regularExpression)
        return ["发给", "发到", "发个", "发一", "发条", "发送", "发消息", "发信息", "发微信", "发短信", "发邮件", "发过去", "发出去", "回复", "回他", "回她", "回个", "回一", "告诉", "转告", "通知", "跟他说", "跟她说", "和他说", "和她说", "说一声", "问一下", "问下", "问问", "问他", "问她", "send", "reply", "tell ", "message "].contains { l.contains($0) } || l.range(of: "((给|向|跟)[^，。,.]{1,12}|(群里|那边)[^，。,.]{0,6})(发|回|说|讲|通知)", options: .regularExpression) != nil
    }

    /// Says who to write to and stops there: "跟妈妈说", "给小王发条消息".
    static func opensMessage(_ said: String) -> Bool {
        let t = said.trimmingCharacters(in: CharacterSet(charactersIn: " 。，、：:？！,.?!"))
        return meansToSend(t) && t.range(of: "(说|说一下|说一声|说句话|讲|讲一下|内容是|(发|回)(一)?(条|个)?(消息|信息|微信|短信|话)?|告诉他|告诉她|回复他|回复她)$", options: .regularExpression) != nil
    }

    /// Return: in a search box it searches, in a chat it speaks for the person, in a terminal it runs things.
    static func enter(_ s: Scene, forced: Bool = false) -> Verdict {
        let what = s.draft.map { $0.isEmpty ? "（没读到内容）" : $0.oneLine.clipped(80) } ?? "（读不到内容）", about = s.about.lowercased()
        if isShell(s.app) || has(s.app, editor) && (about.contains("terminal") || about.contains("终端")) {
            let line = s.draft.flatMap { d in d.split(whereSeparator: \.isNewline).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }.map(String.init) ?? "", t = "在\(s.app)执行：\(line.isEmpty ? "当前命令行" : String(line.oneLine.suffix(80)))"
            let all = (s.draft ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            // A command that cannot be read cannot be judged, nor one that began on a line before.
            let part = line.trimmingCharacters(in: .whitespaces).hasPrefix(">") || all.dropLast().last?.hasSuffix("\\") == true
            return line.isEmpty || part || isDrastic(line) || s.fresh && all.contains(where: isDrastic) ? .confirm(t) : .may(.run, t)
        }
        if !s.button.isEmpty, case let v = label(s.button, role: "button", app: s.app), v != .ok { return v }
        if s.role == "search" || ["搜索", "查找", "search", "find", "地址", "address", "url", "网址"].contains(where: { about.contains($0) }) { return .ok }
        if isMoney(s.app) { return .confirm("在\(s.app)按回车：\(what)") }
        if isChat(s.app) { return .may(.send, "在\(s.app)发送：\(what)") }
        guard isBrowser(s.app) else { return .ok }
        if isLookup(s) { return .ok }
        if post(s.host) != nil { return .may(.send, "在 \(s.host) 发送：\(what)") }
        if people.contains(where: { s.host.contains($0) }) { return .may(.post, "在 \(s.host) 发送：\(what)") }
        if plain.contains(where: { s.host.contains($0) }) { return .ok }
        if forced || s.role == "textarea" { return .confirm("在 \(s.host.isEmpty ? "网页" : s.host) 提交：\(what)") }
        return .ok
    }
    static func key(_ c: Input.Chord, _ s: Scene) -> Verdict {
        if c.key == "return" || c.key == "enter" { return enter(s, forced: c.flags.contains(.maskCommand)) }
        // Space presses whatever button has the focus.
        if c.key == "space", ["button", "menuitem", "link"].contains(s.role) { return label(s.about, role: s.role, app: s.app) }
        if c.flags.contains(.maskCommand) {
            if c.key == "delete" || c.key == "backspace" { return .may(.erase, "删除") }
            if c.key == "q" { return .confirm("退出\(s.app)") }
        }
        return .ok
    }
    /// One short question: what is done, to how many, and the first of them by name.
    static func question(_ s: String, _ names: [String], _ count: Int) -> String {
        // Which key or button does it is of no interest, as long as it does just that.
        let s = ["点击「删除」", "点击「Delete」"].contains(s) ? "删除" : ["点击「发送」", "点击「Send」"].contains(s) ? "发送" : s
        if count > 1 { let l = names.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }; return s + "选中的 \(count) 个" + (l.isEmpty ? "" : "：" + l.prefix(2).joined(separator: "、") + (count > 2 ? " 等" : "")) }
        return names.first.map { s + "：" + $0 } ?? (s == "删除" ? "删除选中的内容" : s)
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
