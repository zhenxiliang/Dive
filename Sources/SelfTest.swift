import CoreGraphics
import Foundation

enum SelfTest {
    static func run() -> Bool {
        var bad = 0, n = 0
        func eq(_ s: String, _ c: Command, line: Int = #line) { n += 1; let r = Parser.parse(s); if r != .command(c) { bad += 1; print("✗ \(line) \(s) → \(r)") } }
        func t(_ v: Bool, _ s: String, line: Int = #line) { n += 1; if !v { bad += 1; print("✗ \(line) \(s)") } }
        eq("click #12", .click(.elem(12), count: 1, right: false))
        eq("click 512 300", .click(.at(512, 300), count: 1, right: false))
        eq("`click #5 3`", .click(.elem(5), count: 3, right: false))
        eq("1. double #2", .click(.elem(2), count: 2, right: false))
        eq("right 10 20", .click(.at(10, 20), count: 1, right: true))
        eq("press #4", .click(.elem(4), count: 1, right: false))
        eq("press cmd+t", .key(["cmd+t"]))
        eq("key down down return", .key(["down", "down", "return"]))
        eq("type \"你好 世界\"", .type("你好 世界"))
        eq("type “你好”", .type("你好"))
        eq("type \"a\\nb \\\"c\\\"\"", .type("a\nb \"c\""))
        eq("set #7 \"海风\"", .set(7, "海风"))
        eq("pick #3 \"杭州\"", .pick(3, "杭州"))
        eq("type #7 \"海风\"", .set(7, "海风"))
        eq("type \"#7\"", .type("#7"))
        eq("scroll down 5", .scroll(nil, dx: 0, dy: -450))
        eq("scroll #9 up", .scroll(.elem(9), dx: 0, dy: 450))
        eq("path 100 200 300 200 | 0 0 5 5", .path([[100, 200, 300, 200], [0, 0, 5, 5]]))
        eq("drag 1 2 3 4", .drag(.at(1, 2), .at(3, 4))); eq("drag 1 2 3 4 5 6", .path([[1, 2, 3, 4, 5, 6]])); eq("drag #12 to \"已完成\"", .drag(.elem(12), .text("已完成"))); eq("drag \"卡片甲\" 到 #3", .drag(.text("卡片甲"), .elem(3))); eq("drag #5 by -200 0", .pull(.elem(5), dx: -200, dy: 0)); eq("slide #7 70%", .slide(.elem(7), 70)); eq("drag \"移动\" near \"甲\" to 500 300", .drag(.beside("移动", "甲"), .at(500, 300)))
        t(Safety.isHumanCheck(["文字 \"请按住滑块，拖动到最右边\""]) && Safety.isHumanCheck(["向右滑动完成验证"]) && Safety.isHumanCheck(["文字 \"点击两个形状相同的物体\""]) && Safety.isHumanCheck(["请依次点击下图中的文字"]) && !Safety.isHumanCheck(["点击图片查看大图", "选择所有商品"]) && !Safety.isHumanCheck(["音量", "拖动卡片可以排序"]), "人机验证认得出")
        // 网页里的大块画面露出多少、要滚多少
        let win = CGRect(x: 0, y: 100, width: 1320, height: 653), half = AX.cutOff(CGRect(x: 210, y: 532, width: 900, height: 600), by: win)
        t(half.map { $0.below && !$0.tall && $0.steps == 5 && abs($0.shown - 0.368) < 0.01 } == true, "游戏只露出上面一截")
        t(AX.cutOff(CGRect(x: 210, y: 120, width: 900, height: 600), by: win) == nil, "整个都在画面里就不提")
        t(AX.cutOff(CGRect(x: 210, y: -300, width: 900, height: 600), by: win).map { !$0.below } == true, "滚过头了要往回")
        t(AX.cutOff(CGRect(x: 210, y: 300, width: 900, height: 900), by: win)?.tall == true, "比窗口还高")
        t(AX.cutOff(CGRect(x: 210, y: 700, width: 320, height: 250), by: win) == nil, "小广告不算")
        // 代码里一条 act 写了几步
        t(Agent.parts("click 145 190; click 665 390") == ["click 145 190", "click 665 390"] && Agent.parts("click 1 2") == ["click 1 2"], "分号隔开的几步")
        t(Agent.parts("type \"甲;乙\"；key return\n") == ["type \"甲;乙\"", "key return"], "引号里的分号不拆")
        // 一口气重复同样的几步
        t(Agent.rhythm(Array(repeating: ["click 1 2", "click 3 4"], count: 5).flatMap { $0 }).map { $0.few == 2 && $0.times == 5 } == true, "两步来回")
        t(Agent.rhythm(["click #1", "click #2", "click #1", "click #2", "click #1", "click #2"]) == nil, "三遍还不算")
        t(Agent.rhythm(Array(repeating: "key down", count: 11)) == nil && Agent.rhythm(Array(repeating: "key down", count: 12)) != nil, "同一个键十二下才算")
        t(Agent.rhythm((1...20).map { "click #\($0)" }) == nil, "各不相同")
        eq("open \"QQ 音乐\"", .open("QQ 音乐"))
        eq("menu \"文件\" \"新建\"", .menu(["文件", "新建"]))
        eq("menu \"文件>新建\"", .menu(["文件", "新建"]))
        eq("menus \"文件\"", .menus(["文件"]))
        eq("wait until \"下载完成\" or \"失败\"", .waitUntil([.text("下载完成"), .text("失败")], every: 0, act: nil)); eq("wait until gone \"缺货\" every 5 key cmd+r", .waitUntil([.gone("缺货")], every: 20, act: "key cmd+r"))
        eq("wait until number 600 200 200 80 <= 5,000 or \"售罄\" every 60 do click \"刷新\"", .waitUntil([.number(CGRect(x: 600, y: 200, width: 200, height: 80), "<=", 5000), .text("售罄")], every: 60, act: "click \"刷新\""))
        eq("wait gone \"Out of stock\" every 60 key cmd+r", .waitUntil([.gone("Out of stock")], every: 60, act: "key cmd+r")); eq("wait \"完成\" or \"失败\"", .waitUntil([.text("完成"), .text("失败")], every: 0, act: nil))
        do { let v = Wall(), t0 = 1e9; for k in 0..<8 { _ = v.ration(now: t0 + Double(k)) }; v.command(true, now: t0 + 10); v.dismissed(); v.command(false, now: t0 + 20); let a = v.ration(now: t0 + 30) > 0; v.command(true, now: t0 + 40); v.command(false, now: t0 + 50); t(a && v.ration(now: t0 + 60) == 0, "误触发一次，不放宽节流") }
        t(Aim.whole("给小王发消息，说我今天晚点到") && Aim.whole("告诉妈妈我周末不在") && !Aim.whole("给小王发消息说然后") && !Aim.whole("跟小王说到"), "说完了没有")
        do {
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("dive-ledger-\(getpid()).json"), b = Ledger(f), n = Ledger.now, one = Ledger.Sum(n: 1, fresh: 100, cached: 900, out: 10, yuan: 0.01); defer { try? FileManager.default.removeItem(at: f) }
            let a = b.begin("把桌面", at: n - 9000); b.bill(one, "m", for: a, at: n - 8900); b.end(a, .loose, at: n - 8800)
            let same = b.begin("把桌面上的截图删掉", at: n - 8000); b.bill(one, "m", for: same, at: n - 7000); b.end(same, .aside, at: n - 6000)
            let c = b.begin("打给 12345678", at: n - 5000); b.bill(one, "m", for: c, at: n - 4500); b.end(c, .done, at: n - 4000); _ = b.begin("", again: a, at: n - 3000); b.end(a, .done, at: n - 2000)
            let x = b.begin("旁边人的话", at: n - 1500); b.bill(one, "m", for: x, at: n - 1400); b.drop(x); let q = b.begin("取消的", at: n - 1000); b.end(q, .stopped, at: n - 900); b.bill(one, "k", for: nil, at: n); b.flush()
            let g = Ledger(f).digest(.month)
            t(a == same && g.deeds.map(\.name) == ["打给 •••", "把桌面上的截图删掉"] && g.deeds.map(\.sum.n) == [1, 2] && g.all.n == 5 && g.rest.n == 2 && abs(g.deeds[1].spent - 3200) < 1 && g.models.count == 2, "每件事的用量，存了再读")
        }
        t(Ledger.tokens(9876) == "9,876" && Ledger.tokens(428_000) == "42.8 万" && Ledger.tokens(400_000) == "40 万" && Ledger.tokens(1_060_000_000) == "10.60 亿" && Ledger.money(.init(n: 2, blind: 2)) == "没填价格" && Ledger.money(.init(n: 1, yuan: 0.0123)) == "0.012 元" && Ledger.long(200_000) == "3 分 20 秒", "用量的写法")
        for x in ["好，这样任务先这些任务先停下吧，先停下。", "都别做了", "这个先停了吧", "把这些任务都取消", "行了，别弄了", "快停下来", "你先停一下吧"] { t(Talk.callsOff(x), "叫停 \(x)") }
        for x in ["把音乐停下来", "别停", "停在第三页", "等下载停了告诉我", "取消订阅", "把闹钟取消", "不要停下来", "先打开计算器", "别做得太花"] { t(!Talk.callsOff(x), "不是叫停 \(x)") }
        for x in ["在这个界面，写：“我想试一下新买的这个”", "输入“你好，我在"] { t(Talk.isDangling(x) && Talk.isDictating(x), "口述还没说完 \(x)") }
        t(!Talk.isDangling("写：“明天见”") && !Talk.isDictating("帮我写一封邮件"), "口述说完了")
        let apps = ["Longbridge", "Pages", "Books", "便笺", "Claude", "微信", "Google Chrome", "计算器", "备忘录", "日历", "Photos", "钉钉", "Lark", "QQ", "Telegram", "Safari浏览器"]
        for x in ["现在帮我打开 Lombregge，看看英伟达最近三个月的走势", "打开language", "打开我的应用程序，让便笺。", "是我的应用程序，朗布瑞吉"] { t(Hearing.called(x, apps).contains("Longbridge"), "按发音找应用 \(x) \(Hearing.called(x, apps))") }
        t(Hearing.called("打开我的应用程序，让便笺。", ["无边记", "文本编辑", "便笺", "Longbridge"], lately: ["Longbridge"]).first == "Longbridge", "刚提过的应用优先")
        for x in ["打开微信", "打开维基百科", "打开便笺", "看看英伟达的走势", "打开 B 站搜一下"] { t(!Hearing.called(x, apps).contains("Longbridge"), "不乱猜 \(x) \(Hearing.called(x, apps))") }
        do {
            let v = CGRect(x: 0, y: 0, width: 1512, height: 940), z = CGSize(width: 460, height: 160), art = CGRect(x: 490, y: 180, width: 540, height: 560)
            t(Bubble.place(z, at: CGPoint(x: 100, y: 500), in: v, off: []) == CGRect(x: 100, y: 340, width: 460, height: 160) && Bubble.place(z, at: CGPoint(x: 600, y: 500), in: v, off: [art]).intersection(art).isNull, "话不盖住画")
            let lines = (0..<9).map { CGRect(x: 280, y: 200 + CGFloat($0) * 26, width: 380, height: 22) }, said = Bubble.place(z, at: CGPoint(x: 300, y: 420), in: v, off: lines)
            t(lines.allSatisfy { !$0.intersects(said) }, "话也不盖住标出来的字")
            for l in ["open \"open \\\"Longbridge\\\"\"", "open open \"Longbridge\"", "open \"Longbridge\""] { if case .command(.open(let n)) = Parser.parse(l) { t(n == "Longbridge", "打开写了两遍：\(l) → \(n)") } else { t(false, "打开写了两遍：\(l)") } }
            for (l, n) in [("stay 5000", 5000), ("stay 5", 5000), ("stay 90000", 60000)] { if case .command(.stay(let m)) = Parser.parse(l) { t(m == n, "停满 \(l)") } else { t(false, "停满 \(l)") } }
            // As they really came: the first in full, the second begun, the first once more, the second in full.
            let told = ["最高 242", "最高 242，最低 118。", "从最高点", "最高 242，最低 118。", "从最高点跌了 51%。", "现在", "从最高点跌了 51%。", "现在反弹了 20%。"].reduce([String]()) { Bubble.join($0, $1, unread: true) }
            t(told == ["最高 242，最低 118。", "从最高点跌了 51%。", "现在反弹了 20%。"], "几句话接着排，不重复、不留半句：\(told)")
            t(Bubble.join(["一"], "二", unread: false) == ["二"] && Bubble.join([String(repeating: "长", count: 200)], String(repeating: "话", count: 100), unread: true) == [String(repeating: "话", count: 100)], "读完了就换掉，太长就去掉最早的")
            let two = CGRect(x: 1512, y: -200, width: 2560, height: 1415), bar = CGRect(x: 520, y: 860, width: 472, height: 68), to = Stage.move(bar, from: v, to: two)
            t(two.contains(to) && abs(to.midX - two.midX) < 2 && abs((two.maxY - to.maxY) - (v.maxY - bar.maxY)) < 1 && v.contains(Stage.move(CGRect(x: 3600, y: 1100, width: 472, height: 68), from: two, to: v)), "浮条换到另一块屏幕的同一个地方")
            var px = [UInt8](repeating: 250, count: 320 * 200 * 3); for y in 150..<160 { for x in 250..<275 { for c in 0..<3 { px[(y * 320 + x) * 3 + c] = c == 1 ? 180 : 40 } } }
            let k = Reflex.Small(w: 320, h: 200, px: px)
            t(Agent.blank(k, CGPoint(x: 0.3, y: 0.7)) && !Agent.blank(k, CGPoint(x: 0.82, y: 0.775)) && !Agent.blank(k, CGPoint(x: 0.79, y: 0.775)) && !Agent.blank(nil, CGPoint(x: 0.3, y: 0.7)), "空白处不当成按钮")
            let p = Brain.Pace(); let a = p.patience(small: false, at: 1000); for i in 0..<5 { p.took(3000, small: false, at: Double(i) * 1000) }
            t(a == 1100 && p.patience(small: false, at: 6000) == 5400 && p.patience(small: true, at: 6000) == 1100 && p.patience(small: false, at: 90_000) == 1100, "都慢的时候不再补发")
        }
        t(Safety.question("删除", ["a.png", "a.png", "b.png"], 11) == "删除选中的 11 个：a.png、b.png 等" && Safety.question("点击「删除」", ["合同.pdf"], 1) == "删除：合同.pdf" && Safety.question("删除", [], 0) == "删除选中的内容" && Safety.question("点击「全部删除」", [], 0) == "点击「全部删除」" && Safety.question("在微信发送：好", [], 1) == "在微信发送：好", "删除和发送前的问句")
        t(Hearing.near("打开克洛特的设置", ["Claude", "鹈鹕"]).first == "Claude" && Hearing.near("画一只提壶骑自行车", ["鹈鹕", "骆驼"]).first == "鹈鹕" && Hearing.near("今天天气不错", ["鹈鹕", "Claude"]).isEmpty, "按读音挑词")
        t(Hearing.agree("画一只提壶骑自行车", "画一只鹈鹕骑自行车", but: "鹈鹕") && !Hearing.agree("今天天气怎么样", "便笺怎么样鹈鹕", but: "鹈鹕") && !Hearing.agree("帮我把这个窗口关掉", "鹈鹕", but: "鹈鹕"), "重听只许换那一个词")
        t(Updates.newer("0.22", than: "0.21") && Updates.newer("0.10", than: "0.9") && !Updates.newer("0.21", than: "0.21") && !Updates.newer("0.9", than: "0.22"), "版本先后")
        eq("wait 500", .wait(500)); eq("wait 2", .wait(2000)); eq("wait \"完成\"", .waitText("完成"))
        eq("look", .look(desktop: false)); eq("look desktop", .look(desktop: true)); eq("look desktop 2", .screen(2))
        eq("point #3 \"点这里\"", .point(.elem(3), "点这里"))
        eq("keep \"赢或输\"", .keep("赢或输")); eq("find \"第 5 期\"", .find("第 5 期"))
        eq("plan \"查价格\" \"写表格\"", .plan(["查价格", "写表格"])); eq("plan \"查价格；写表格\"", .plan(["查价格", "写表格"])); eq("tick 1 2", .tick([1, 2])); eq("note \"LG 2199 元\"", .note("LG 2199 元"))
        eq("show \"结果\" \"A 1 元\" \"B 2 元\"", .show(["结果", "A 1 元", "B 2 元"])); eq("show \"结果\\nA 1 元\"", .show(["结果", "A 1 元"]))
        eq("use 245 160 300 715", .use(.at(245, 160), .at(300, 715))); eq("use #3 300 715", .use(.elem(3), .at(300, 715))); eq("see \"阳光75\"", .see("阳光75"))
        eq("grid 草地 5 9 52 238 956 978", .grid("草地", rows: 5, cols: 9, [52, 238, 956, 978])); eq("use 245 160 草地:1:3", .use(.at(245, 160), .cell("草地", 1, 3))); eq("click 棋盘：2：4", .click(.cell("棋盘", 2, 4), count: 1, right: false))
        eq("click \"发送\"", .click(.text("发送"), count: 1, right: false)); eq("use \"向日葵\" 草地:3:1", .use(.text("向日葵"), .cell("草地", 3, 1)))
        eq("click \"详情\" near \"云帆 P27K\"", .click(.beside("详情", "云帆 P27K"), count: 1, right: false)); eq("click \"详情\"（标价 2199 元）", .click(.beside("详情", "标价2199元"), count: 1, right: false)); eq("click \"加入\" near \"A\" 2", .click(.beside("加入", "A"), count: 2, right: false))
        eq("remember \"以后默认用电脑版 QQ\"", .remember("以后默认用电脑版 QQ")); eq("interrupt", .interrupt)
        for (g, w) in [("你好，现在你帮我打开 Chrome，然后帮我玩一局植物大战僵尸", "玩一局植物大战僵尸"), ("帮我打开 QQ", "打开 QQ"), ("你现在帮我打开 QQ，然后给小明发送你好", "给小明发送你好"), ("你现在先去打开 http://127.0.0.1:18080/gate.html 点一下刷新按钮", "打开网页")] { t(Agent.title(g).hasPrefix(w), "任务名 \(g) → \(Agent.title(g))") }
        t(Habits.asked("以后默认使用电脑版的 QQ") && Habits.asked("记住，发消息用 QQ") && !Habits.asked("帮我打开 QQ"), "要亲口说了才记")
        eq("place left", .place("left", nil)); eq("place full 屏2", .place("full", 2)); eq("front", .front)
        eq("done \"好了\"", .done("好了")); eq("hold d 600", .hold("d", 600))
        for s in ["click", "click 5200 3", "fly #3", "type \"abc", "key foo+x", "path 1 2 3", "set 7 \"x\""] { n += 1; if case .bad = Parser.parse(s) {} else { bad += 1; print("✗ 应当拒绝 \(s)") } }
        t((String(repeating: "长", count: 80) + " 157.3万 2001 14:13").ends(60).hasSuffix("157.3万 2001 14:13") && String(repeating: "长", count: 80).ends(60).count <= 61 && "短".ends(60) == "短", "长标题保留尾巴上的数字")
        // Every app can be seen unless it was switched off.
        t(Prefs.hidden.isEmpty || !Prefs.headless, "默认一个都不关")
        do {
            let was = Prefs.hidden; Prefs.hidden = ["com.tencent.qq"]; defer { Prefs.hidden = was }
            t(Prefs.isHidden("com.tencent.qq") && Prefs.isHidden("com.tencent.QQ.helper") && !Prefs.isHidden("com.tencent.qqmusic") && !Prefs.isHidden(Optional<String>.none), "只关掉指定的那个")
        }
        for n in ["买入", "确认卖出", "市价买入", "平仓", "Buy now"] { t(Safety.label(n, role: "button", app: "Safari") == .refuse("买卖下单和转账请你自己点"), "不替人下单 \(n)") }
        for (n, r) in [("买盘", "button"), ("巴菲特买入苹果", "link"), ("买入", "tab"), ("交易", "tab"), ("历史订单", "button")] { t(Safety.label(n, role: r, app: "Safari") == .ok, "看行情不用问 \(n)") }
        if let m = Apps.installed().first(where: { Safety.isMoney($0.name) })?.name {
            for n in ["撤单", "提交", "出金"] { t(Safety.label(n, role: "button", app: m) == .refuse("买卖下单和转账请你自己点"), "\(m) 里不碰 \(n)") }
            t(Safety.label("确认", role: "button", app: m) != .ok && Safety.label("5 日", role: "button", app: m) == .ok && Safety.label("历史订单", role: "tab", app: m) == .ok && Safety.enter(Safety.Scene(app: m)) != .ok, "\(m) 里先问再确认，看图表不用问")
        }
        t(Models.address("https://a.example") == "https://a.example/v1" && Models.address("a.example/v1/chat/completions/") == "https://a.example/v1" && Models.address("http://a.example") == nil && Models.address("http://127.0.0.1:9/v1") != nil && Models.address("  ") == nil, "模型地址")
        t(Models.match("Demo 1.2 Vision", ["demo-1.2", "demo-1.2-vision-mini", "demo-1.2-vision"]) == "demo-1.2-vision" && Models.match("甲", ["乙"]) == nil, "按名字找模型")
        t(!Safety.isMoney("Safari") && !Safety.isMoney("计算器"), "普通应用不受影响")
        // Nothing leaves without a command.
        do {
            let w = Wall()
            t(!w.lets(.command) && !w.lets(.weigh) && w.held == 2, "没有指令就不发")
            w.heard(); t(w.lets(.weigh) && !w.lets(.command), "刚说完话只能问是不是对它说的")
            w.command(true); t(w.lets(.command) && w.lets(.weigh), "有指令才放行"); w.command(false, now: -200_000); t(!w.lets(.command), "做完就关上")
            for i in 0..<6 { t(w.ration(now: 500_000 + Double(i) * 1000) == 0, "几句话随到随问") }
            t(w.ration(now: 506_000) > 0 && w.ration(now: 507_000) > 0, "说得太密就先记着"); t(w.ration(now: 515_000) == 0 && w.ration(now: 515_500) > 0, "每 8 秒最多一次"); t(w.ration(now: 700_000) == 0, "安静下来又随到随问")
            var n = 0; for i in 0..<1800 { if w.ration(now: 2_000_000 + Double(i) * 2000) == 0 { n += 1 } }; t(n < 470, "一小时不停说话最多问 \(n) 次")
            for _ in 0..<9 { _ = w.ration(now: 9_000_000) }; w.question(); t(w.ration(now: 9_000_100) == 0, "等回答时都听"); w.command(true); t(w.ration(now: 9_000_200) == 0, "做事时都听"); w.command(false, now: 9_000_300); t(w.ration(now: 9_050_000) == 0, "刚做完时还听")
            let quiet = Date(timeIntervalSince1970: 1_797_897_600 + 20 * 3600), busy = Date(timeIntervalSince1970: 1_797_897_600 + 7 * 3600)
            t(!Meter.busyHour(quiet) && Meter.busyHour(busy) && abs(Meter.cost(fresh: 1_000_000, cached: 0, out: 0, at: quiet) - 0.15 * Meter.yuan) < 0.001 && abs(Meter.cost(fresh: 0, cached: 1_000_000, out: 1_000_000, at: busy) - 1.206 * Meter.yuan) < 0.001, "价钱")
            let g = AX.gather(tabs: [(1, "首页", false), (2, "小字", false), (3, "小字", false), (4, "闲鱼", true)])
            t(g == "[标签页] 共 4 个，click #编号 切换：当前 #4 闲鱼｜#1 首页｜#2 小字（同名 2 个）", "标签页写成一行")
            var m = Markup(); let k = m.feed("<｜｜DSML｜｜ invoke name=\"key cmd+l</｜｜DSML｜｜ parameter>") + m.finish(); t(k == ["key cmd+l"], "写错位置的标记")
        }
        // Sure, unsure, refused: three different things.
        t(Placement.read(took: true, placed: true, freed: true) == .done && Placement.read(took: true, placed: false, freed: true) == .unsure && Placement.read(took: true, placed: true, freed: false) == .refused && Placement.read(took: false, placed: false, freed: false) == .unavailable && !Placement.unsure.text.contains("成功"), "放没放成分清楚")
        // Reflexes: any condition with any action, as the model writes them.
        do {
            for l in ["reflex \"接\" when see \"球\" below 700 do click it", "reflex \"拍\" when see \"鸟\" below \"口\" +30 do key space", "reflex \"跳\" when change 230 600 90 120 rest 300 do key space", "reflex \"关\" when text \"稍后 do 再说\" once do click \"稍后再说\"", "reflex \"买\" when number 30 90 80 40 >= 100 and like \"卡\" do click \"卡\"; click 500 400", "reflex \"翻\" when every 3000 do scroll down 5", "reflex \"躲\" when still 0 0 100 100 900 and gone \"x\" in 0 0 500 500 do hold left right 200"] {
                let r = Nerve.parse(l); t(r.0 != nil, "反射能读懂：\(l) \(r.1)"); if case .command(.reflex) = Parser.parse(l) {} else { t(false, "当成命令：\(l)") }
            }
            for l in ["reflex \"a\" do click it", "reflex \"a\" when see do click it", "reflex \"a\" when wind 3 do key space", "reflex \"a\" when change 1 2 do key a"] { t(Nerve.parse(l).0 == nil, "写错的要拒绝：\(l)") }
            t(Nerve.fill("click it 0 -40", CGPoint(x: 0.5, y: 0.3)) == "click 500 260" && Nerve.fill("key space", nil) == "key space" && Nerve.fill("click it", nil) == nil && Nerve.fill("click \"it\"", nil) == "click \"it\"", "it 换成看到的位置")
            func pic(_ bx: Int, _ by: Int, dot: Bool = true) -> Reflex.Small { var p = [UInt8](repeating: 50, count: 320 * 240 * 3); if dot { for y in -6...6 { for x in -6...6 { let i = ((by + y) * 320 + bx + x) * 3, d = x * x + y * y; if d <= 36 { p[i] = d < 9 ? 250 : 230; p[i + 1] = d < 9 ? 250 : 40; p[i + 2] = 40 } } } }; return .init(w: 320, h: 240, px: p) }
            let a = pic(100, 60), sh = ["球": Nerve.Shape(px: Reflex.cut(a, 100, 60, 7, "球")!, home: CGPoint(x: 100 / 320.0, y: 60 / 240.0))]
            func see(_ l: String, _ now: Reflex.Small, base: Reflex.Small? = nil, words: [Effects.Word] = [], last: Double = 0) -> (Bool, [CGPoint]) { Nerve.parse(l).0!.holds(.init(now: now, at: 5000, base: base, past: [], shapes: sh, words: words, last: last)) }
            let low = pic(200, 180), hit = see("reflex \"接\" when see \"球\" below 700 do click it", low)
            t(hit.0 && abs(hit.1[0].x - 200 / 320.0) < 0.01 && abs(hit.1[0].y - 0.75) < 0.01, "看见并知道在哪：\(hit.1)")
            t(!see("reflex \"接\" when see \"球\" below 700 do click it", a).0 && see("reflex \"接\" when see \"球\" in 200 100 300 300 do click it", a).0 && !see("reflex \"接\" when see \"球\" in 500 500 400 400 do click it", a).0, "位置条件")
            t(see("reflex \"没\" when gone \"球\" do key a", pic(0, 0, dot: false)).0 && !see("reflex \"没\" when gone \"球\" do key a", a).0 && see("reflex \"亮\" when like \"球\" do key a", a).0 && !see("reflex \"亮\" when like \"球\" do key a", low).0, "不见了、和原来一样")
            t(see("reflex \"变\" when change 580 700 90 100 do key a", low, base: a).0 && !see("reflex \"变\" when change 0 0 100 100 do key a", low, base: a).0, "一块地方变了")
            let ws = [Effects.Word(text: "金币 120", x: 60, y: 100), Effects.Word(text: "点击继续", x: 500, y: 800)]
            t(see("reflex \"买\" when number 20 80 90 50 >= 100 do key a", a, words: ws).0 && !see("reflex \"买\" when number 20 80 90 50 >= 200 do key a", a, words: ws).0 && see("reflex \"继\" when text \"点击继续\" do click it", a, words: ws).1.first == CGPoint(x: 0.5, y: 0.8), "读数字和字")
            t(see("reflex \"时\" when every 3000 do key a", a, last: 1000).0 && !see("reflex \"时\" when every 3000 do key a", a, last: 3000).0, "每隔一段时间")
        }
        // Paper and pencil.
        do {
            var m = Markup(), o: [String] = []; for l in ["see \"x\"", "```js", "const a = [1,", "2];", "print(a.length)", "```", "click #1"] { o += m.feed(l) }
            t(o.count == 3 && o[0] == "see \"x\"" && o[2] == "click #1", "一段代码算一条命令")
            var w = Markup(), y: [String] = []; for l in ["```js", "keep \"到结束\"", "key left", "```"] { y += w.feed(l) }; t(y == ["keep \"到结束\"", "key left"], "包在代码里的命令还是命令：\(y)")
            // Drawing: elements arrive piece by piece, and what follows them is a command again.
            var g = Markup(), d: [String] = []; for l in ["see \"太阳\"", "```svg screen", "<svg viewBox=\"0 0 1600 900\">", "<circle cx='5'", " r='3'/><text x=\"1\">a > b</text>", "<!-- 注释 -->", "</svg>", "```", "done \"好了\""] { d += g.feed(l) }
            t(d == ["see \"太阳\"", "sheet screen", "ink <svg viewBox=\"0 0 1600 900\">", "ink <circle cx='5'  r='3'/>", "ink <text x=\"1\">a > b</text>", "ink </svg>", "sheet end", "done \"好了\""], "画图的元素一个个交出来：\(d)")
            var g2 = Markup(), d2: [String] = []; for l in ["<svg>", "<line x1=\"1\"/>", "</svg>", "done \"\""] { d2 += g2.feed(l) }; t(d2.first == "sheet" && d2.last == "done \"\"" && g2.finish() == ["sheet end"], "没写围栏也认得：\(d2)")
            t(Markup.plain("ink <g>") == "<g>" && Markup.plain("sheet screen") == "```svg screen" && Markup.plain("sheet end") == "```" && Parser.parse("sheet 10 20 300 400") == .command(.sheet(.part, [10, 20, 300, 400])) && Parser.parse("clear \"帽子\" \"太阳\"") == .command(.clear(["帽子", "太阳"])) && Parser.parse("clear 全部擦掉") == .command(.clear([])) && Parser.parse("sheet add") == .command(.sheet(nil, nil)) && Parser.parse("size 1.6") == .command(.letters(1.6)), "画图命令的写法")
            func box(_ s: String) -> [Int] { (Svg.path(s)?.boundingBoxOfPath).map { [$0.minX, $0.minY, $0.maxX, $0.maxY].map { Int($0.rounded()) } } ?? [] }
            t(box("M10 10h20v30H10z") == [10, 10, 30, 40] && box("m10,10 l5-5.5.5") == [10, 5, 15, 10] && box("M0 0C0 10 10 10 10 0S20-10 20 0") == [0, -8, 20, 8] && box("M100 100A50 50 0 0 1 200 100") == [100, 50, 200, 100] && box("M0 0a5 5 0 1110 0") == [0, -5, 10, 0] && box("10 10") == [], "路径读得对：\(box("m10,10 l5-5.5.5")) \(box("M0 0C0 10 10 10 10 0S20-10 20 0")) \(box("M0 0a5 5 0 1110 0"))")
            func fig(_ s: String, flat: Bool = false) -> Figure? { var v = Svg(rect: CGRect(x: 100, y: 50, width: 2000, height: 1000), flat: flat); if case .figure(let f) = v.take(s) { return f }; return nil }
            t(fig("<circle cx=\"500\" cy=\"500\" r=\"100\"/>")?.box == CGRect(x: 1000, y: 450, width: 200, height: 200) && fig("<circle cx=\"500\" cy=\"500\" r=\"100\"/>", flat: true).map { abs($0.box.width - $0.box.height) < 0.01 && $0.box.midX == 1100 && $0.fill == nil && $0.stroke != nil } == true && fig("<line x1=\"0\" y1=\"0\" x2=\"1000\" y2=\"1000\"/>", flat: true)?.box == CGRect(x: 100, y: 50, width: 2000, height: 1000), "圆还是圆，线两头对得准")
            t(fig("<ellipse cx=\"600\" cy=\"300\" rx=\"50\" ry=\"20\" transform=\"rotate(-20)\"/>", flat: true).map { abs($0.box.midX - 1300) < 1 && abs($0.box.midY - 350) < 1 } == true, "没写中心的旋转就地转")
            t(fig("<line x1=1 y1=1 x2=9 y2=9 marker-end=\"url(#a)\"/>")?.tips.1 == true && fig("<rect/>") == nil && fig("<text x='1' y='2'>一 &amp; 二</text>")?.words?.s == "一 & 二" && Svg.colour("#f00")?.components == Svg.colour("rgb(255,0,0)")?.components && Svg.colour("hsl(0,100%,50%)") != nil && Svg.colour("乱写") == nil, "箭头、文字和颜色")
            func cells(_ s: String) -> [String]? { var v = Svg(rect: CGRect(x: 0, y: 0, width: 1600, height: 900), flat: false); _ = v.take("<svg viewBox=\"0 0 1600 900\">"); if case .figures(let l) = v.take(s) { let w = l.compactMap { f in f.words.map { "\(f.names.last ?? "")=\($0.s)" } }; return l.allSatisfy { CGRect(x: -2, y: -2, width: 1604, height: 904).contains($0.box) } ? w : nil }; return nil }
            t(cells("<table id=\"课\">\n| 时间 | 周一 |\n|---|---|\n上午 | 数学 & 语文\n下午||\n</table>") == ["课:1:1=时间", "课:2:1=上午", "课:3:1=下午", "课:1:2=周一", "课:2:2=数学 & 语文"] && cells("<table><tr><th>甲</th><th>乙</th></tr><tr><td>1</td><td>2</td></tr></table>") == ["表格:1:1=甲", "表格:2:1=1", "表格:1:2=乙", "表格:2:2=2"], "表格由本机排：\(cells("<table id=\"课\">\n| 时间 | 周一 |\n|---|---|\n上午 | 数学 & 语文\n下午||\n</table>") ?? [])")
            func bars(_ s: String) -> [CGRect]? { var v = Svg(rect: CGRect(x: 0, y: 0, width: 1600, height: 900), flat: false); _ = v.take("<svg viewBox=\"0 0 1600 900\">"); if case .figures(let l) = v.take(s) { return l.dropFirst().filter { $0.fill != nil && $0.words == nil && $0.stroke == nil }.map(\.box) }; return nil }
            let bar = bars("<chart>\n一月|30\n二月|45\n三月|60\n四月|-15\n</chart>") ?? []
            t(bar.count == 4 && abs(bar[2].height - bar[0].height * 2) < 0.5 && abs(bar[1].height - bar[0].height * 1.5) < 0.5 && abs(bar[0].maxY - bar[2].maxY) < 0.5 && abs(bar[3].minY - bar[0].maxY) < 0.5 && abs(bar[3].height * 2 - bar[0].height) < 0.5, "柱子和数字成比例，都从 0 起")
            do { var v = Svg(rect: CGRect(x: 0, y: 0, width: 1600, height: 900), flat: false); _ = v.take("<chart x=\"60\" y=\"60\" width=\"1480\" height=\"780\">甲|1\n乙|2</chart>"); t(v.view.width == 1600, "没写纸多大，按坐标看出是宽的那种") }
            do { var m = Markup(); t(m.feed("```svg") + m.feed("<svg screen>") == ["sheet ", "sheet screen", "ink <svg screen>"], "screen 写在里面也认") }
            let page1 = "Star 140.6k，Fork 27,800；评分 9.7 分，霸王别姬 9.6，海拔 8,848.86 米"
            t(Source.unseen("<chart>a|140600\nb|27800</chart>", in: page1).isEmpty && Source.unseen("<table>片|分\n肖|9.7\n霸|9.6</table>", in: page1).isEmpty && Source.unseen("<chart>珠|8848.86\nK2|8611\n干|8586</chart>", in: page1) == ["8611", "8586"] && Source.unseen("<chart>a|85000\nb|150000\nc|61000</chart>", in: page1).count == 3 && Source.unseen("<chart>甲|3\n乙|2</chart>", in: "").isEmpty, "图表里的数字有没有出处")
            t(bars("<chart>天|周一|周二|周三\n气温|1|2|3</chart>").map { $0.count == 3 && $0[0].minX < $0[1].minX && $0[1].minX < $0[2].minX && abs($0[2].height - $0[0].height * 3) < 0.5 } == true, "横着写的一行数会转过来")
            t(Svg.fold("华东地区线下门店销售合计", 6) == ["华东地区线下", "门店销售合计"] && Svg.fold("GPT Skydive 日常", 8) == ["GPT Skydive", "日常"] && Svg.fold("一二三四五六七八九", 3, most: 2) == ["一二三", "四五…"] && Svg.fold("短", 5) == ["短"], "长名字折成几行")
            t(bars("<chart>发布会｜全程|3\n第二个|2\n第三|个|1</chart>").map { $0.count == 3 } == true, "名字里的竖线不是分隔")
            t(Moment.parse("2026-12-26 19:30") == [.year: 2026, .month: 12, .day: 26, .hour: 19, .minute: 30, .second: 0] && Moment.parse("晚上七点半").isEmpty && Moment.parse("下午7点半") == [.hour: 19, .minute: 30, .second: 0] && Moment.parse("12:05 AM") == [.hour: 0, .minute: 5, .second: 0] && Moment.parse("明天").isEmpty, "时间和日期的写法")
            func steps(_ x: String) -> [String: CGRect] { var v = Svg(rect: CGRect(x: 0, y: 0, width: 1600, height: 900), flat: false); guard case .figures(let f) = v.take("<flow id=\"流\" x=\"40\" y=\"40\" width=\"1520\" height=\"820\">\n\(x)\n</flow>") else { return [:] }; var out: [String: CGRect] = [:]; for g in f where g.words == nil { if let n = g.names.last, n.hasPrefix("流:"), !n.contains("→"), let p = g.path { out[String(n.dropFirst(2))] = p.boundingBox } }; return out }
            let long = (1...14).map { "第\($0)步" }, one = steps(long.joined(separator: " -> ")), two = steps(long.joined(separator: " → ").replacingOccurrences(of: "第7步", with: "第7步 → 加的") + "\n第3步 -> 退回 | 不行\n退回 -> 第1步"), all = Array(two.values)
            t(one.count == 14 && two.count == 16 && all.indices.allSatisfy { i in all.indices.allSatisfy { $0 == i || !all[$0].intersects(all[i]) } } && all.allSatisfy { CGRect(x: 40, y: 40, width: 1520, height: 820).contains($0) } && steps("只有一步").isEmpty, "流程图加一步，别的都在，谁也不压着谁")
            t(bars("<chart type=\"pie\">甲|1\n乙|3</chart>") != nil && bars("<chart>没有数字</chart>") == nil, "饼图；没有数字就说明写法")
            // A passage over three lines, with a neighbouring column and a letter read wrongly.
            let page: [(line: Passage.Line, Int)] = [("目录", 0.02, 0.1), ("鵜鶘（學名：Pelecanus），又稱鵜鶘", 0.2, 0.1), ("外观", 0.8, 0.12), ("布袋鵝，是鵜鶘科下唯一的屬，皆為大型", 0.2, 0.14), ("水鳥。牠們的特徵是長長的鳥喙", 0.2, 0.18), ("在吞下前，先將囊中的水濾掉", 0.2, 0.22)].enumerated().map { (Passage.Line(text: $1.0, box: CGRect(x: $1.1, y: $1.2, width: Double($1.0.count) * 0.02, height: 0.03)), $0) }
            func marked(_ a: String, _ b: String) -> [[Int]]? { Passage.find(a, b, page) { _, _ in nil }?.map { [Int(($0.minX * 100).rounded()), Int(($0.minY * 100).rounded()), Int(($0.maxX * 100).rounded())] } }
            t(marked("鹈鹕（学名", "皆为大型水鸟。")?.count == 3 && marked("鹈鹕（学名", "皆为大型水鸟。")?.last?.first == 20 && (marked("鹈鹕（学名", "皆为大型水鸟。")?.last?.last ?? 99) < 28 && marked("唯一的屬", "") == [[38, 14, 46]] && marked("根本没有这句话呀", "") == nil, "按文字找到每一行：\(marked("鹈鹕（学名", "皆为大型水鸟。") ?? []) \(marked("唯一的屬", "") ?? [])")
            t(Svg.colour("white")!.light > 0.99 && Svg.colour("#333")!.light < 0.3, "深浅")
            t(Svg.transform("translate(10,20) scale(2)") == CGAffineTransform(a: 2, b: 0, c: 0, d: 2, tx: 10, ty: 20), "先缩放后平移")
            t(["擦掉", "擦了吧", "都擦掉吧", "清屏", "把它擦掉", "不用再画了，都擦掉", "不用再绘制了", "别画了", "收起来吧"].allSatisfy(Quick.wipes) && !["画一只猫", "把第二行删掉", "擦黑板", "不用再说了"].contains(where: Quick.wipes), "听得出是要擦掉")
            t(Markup.plain(o[1]) == "```js\nconst a = [1,\n2];\nprint(a.length)\n```" && Markup.plain("key left") == "key left", "代码在上文里还是原样")
            t(Agent.asTyped("Hello", "hello") == "hello" && Agent.asTyped("前面 Hello world", "hello") == "前面 hello world" && Agent.asTyped("he said “hi”", "said \"hi\"") == "he said \"hi\"" && Agent.asTyped("hello", "hello") == nil && Agent.asTyped("别的", "hello") == nil, "系统改了大小写和引号要改回来")
            var h = Markup(), z: [String] = []; for l in ["```js \"走\" when still 0 0 500 500 300 rest 400", "act('key left')", "```"] { z += h.feed(l) }
            let (nv, bad) = Nerve.parse(z.first ?? ""); t(nv?.name == "走" && nv?.rest == 400 && nv?.acts.count == 1 && nv?.acts.first?.hasPrefix("js ") == true, "带条件的代码是反射：\(bad)")
            let p8 = { (r: UInt8, g: UInt8, b: UInt8) in Array(repeating: [r, g, b], count: 64).flatMap { $0 } }
            t(Board.name(p8(250, 250, 250)) == "白" && Board.name(p8(153, 153, 153)) == "灰" && Board.name(p8(220, 40, 30)) == "红" && Board.name(p8(30, 90, 220)) == "蓝" && !Board.same(p8(250, 250, 250), p8(153, 153, 153)) && Board.same(p8(250, 250, 250), p8(246, 247, 246)), "格子的颜色认得准")
; if case .command(.js(let c)) = Parser.parse(o[1]) { t(c.contains("const a = [1,\n2];"), "代码原样传到") } else { t(false, "js 解析") }
        }
        // Hands: everything a person does with a mouse and a keyboard.
        for (l, w) in [("middle #3", Command.tap(.elem(3), button: 2, count: 1, ms: 24)), ("long 500 400 900", .tap(.at(500, 400), button: 0, count: 1, ms: 900)), ("move \"文件\"", .hover(.text("文件"), 350)), ("click #3 with cmd+shift", .with("cmd+shift", .click(.elem(3), count: 1, right: false))), ("drag #1 to #2 with opt", .with("opt", .drag(.elem(1), .elem(2)))), ("hold w shift 600", .together(["w", "shift"], 600)), ("down w", .press(["w"])), ("up", .release([])), ("up w", .release(["w"])), ("down mouse 100 200", .grab(.at(100, 200))), ("up mouse 300 200", .letGo(.at(300, 200))), ("reflex off \"a\"", .unreflex("a")), ("reflex off", .unreflex(nil)), ("shape \"球\" 500 300 40", .shape("球", .at(500, 300), 40)), ("type \"come with me\"", .type("come with me"))] { t(Parser.parse(l) == .command(w), "手的动作「\(l)」→ \(Parser.parse(l))") }
        do { let l = Input.Lease(); t(l.valid, "有效"); l.revoke(); t(!l.valid && Input.$lease.withValue(l) { !Input.allowed } && Input.allowed, "收回之后不再动手") }
        // What an action did, told from the picture alone.
        do {
            func pic(_ f: (Int, Int) -> UInt8) -> Reflex.Small { var p = [UInt8](repeating: 0, count: 320 * 240 * 3); for y in 0..<240 { for x in 0..<320 { let v = f(x, y), i = (y * 320 + x) * 3; p[i] = v; p[i + 1] = v; p[i + 2] = v } }; return .init(w: 320, h: 240, px: p) }
            let a = pic { _, _ in 60 }, b = pic { x, y in (40..<72).contains(x) && (40..<72).contains(y) ? 200 : 60 }, c = pic { x, y in y < 200 ? 180 : 60 }
            t(Effects.say(a, a, busy: []) == "画面没有任何变化" && Effects.say(a, b, busy: []).contains("(175,233)") && Effects.say(a, c, busy: []) == "整个画面都变了", "变化在哪：\(Effects.say(a, b, busy: []))")
            t(Effects.say(a, b, busy: Effects.changed(a, b)).contains("没有别的变化"), "本来就在动的不算")
            typealias W = Effects.Word
            let n = Effects.news([W(text: "Score 12", x: 100, y: 50), W(text: "你的回合", x: 500, y: 900)], [W(text: "Score 16", x: 102, y: 50), W(text: "Game over", x: 500, y: 500)])
            t(n.contains("「Score 12」变成「Score 16」") && n.contains("出现「Game over」") && n.contains("「你的回合」不见了"), "字的变化：\(n)")
        }
        // The board is aligned to the lines in the picture, however roughly it was described.
        do {
            func lawn(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ rows: Int, _ cols: Int, flat: Bool = false) -> Reflex.Small {
                let w = 334, h = 250; var px = [UInt8](repeating: 90, count: w * h * 3)
                for y in 0..<h { for x in 0..<w {
                    let fx = (Double(x) / Double(w) * 1000 - x0) / (x1 - x0), fy = (Double(y) / Double(h) * 1000 - y0) / (y1 - y0), i = (y * w + x) * 3
                    guard fx >= 0, fx < 1, fy >= 0, fy < 1, !flat else { continue }
                    let odd = (Int(fx * Double(cols)) + Int(fy * Double(rows))) % 2 == 0
                    (px[i], px[i + 1], px[i + 2]) = odd ? (98, 178, 66) : (80, 158, 50)
                } }
                return Reflex.Small(w: w, h: h, px: px)
            }
            let true_ = [128.0, 203, 940, 982], s = lawn(128, 203, 940, 982, 5, 9)
            for said in [[128.0, 200, 940, 900], [140, 215, 930, 960], [128, 205, 940, 985], [118, 190, 955, 1000]] {
                let f = Reflex.fit(s, rows: 5, cols: 9, box: said); t(f.map { zip($0, true_).allSatisfy { abs($0.0 - $0.1) < 7 } } ?? false, "棋盘对准 \(said) → \(f?.map { Int($0) } ?? [])")
            }
            t(Reflex.fit(lawn(0, 0, 1000, 1000, 5, 9, flat: true), rows: 5, cols: 9, box: [128, 200, 940, 900]) == nil, "没有格线就不动")
        }
        // Going round in circles: the very pattern seen in a real game, one step that works and one that never does, for 90 seconds.
        do {
            let card = CGPoint(x: 0.435, y: 0.48), place = CGPoint(x: 0.6, y: 0.7), other = CGPoint(x: 0.6, y: 0.5)
            var r = Rut(), clicks = 0, at = 0.0, warned = 0.0
            while at < 90_000 {
                r.note(card, worked: true, now: at); at += 1100
                let p = CGPoint(x: place.x, y: place.y + (Int(at / 1100) % 4 == 1 ? 0.02 : 0))
                if r.blocked(p, now: at) == nil { clicks += 1; r.note(p, worked: false, now: at) }
                if warned == 0, r.warning(now: at) != nil { warned = at }
                at += 1100
            }
            t(clicks <= 7, "放不下的位置 90 秒里只点了 \(clicks) 次"); t(warned > 0 && warned < 8000, "\(Int(warned)) 毫秒时提醒")
            t(r.warning(now: at)?.contains("(435, 480)") == true && r.warning(now: at)?.contains("前一步有反应不代表") == true, "说清是哪两步")
            t(r.idle(card, now: at) && r.blocked(other, now: at) == nil && r.blocked(card, now: at) == nil, "别的位置照常能点")
            r.note(place, worked: true, now: at); t(r.blocked(place, now: at) == nil && r.warning(now: at) == nil, "一旦成功就不再拦")
            var kept = Rut(); kept.note(card, worked: true, now: 0); for k in 1...4 { kept.note(card, worked: false, now: Double(k) * 900) }
            t(kept.blocked(card, now: 3700) == nil && kept.warning(now: 3700) == nil && kept.proven(card) && kept.placing(place, now: 3700), "已经选中的卡片不算打转")
            var few = Rut(); few.note(place, worked: false, now: 0); few.note(place, worked: false, now: 1000); t(few.blocked(place, now: 1100) == nil && few.warning(now: 1100) == nil, "两次没反应还允许再试")
            t(Rut.rest(3) == 6000 && Rut.rest(5) == 24_000 && Rut.rest(12) == 45_000, "越试歇得越久，最多 45 秒")
        }
        // Moving things are found again, cut free of their background.
        do {
            func frame(_ bx: Double, _ by: Double) -> Reflex.Small {
                var px = [UInt8](repeating: 0, count: 200 * 130 * 3)
                for y in 0..<130 { for x in 0..<200 {
                    let i = (y * 200 + x) * 3, back = (x / 9 + y / 7) % 3 == 0
                    var c = back ? (60, 70, 80) : (36, 40, 48)
                    let d = hypot(Double(x) - bx, Double(y) - by); if d <= 6 { c = d < 2 ? (250, 250, 250) : (240, 60, 50) }
                    (px[i], px[i + 1], px[i + 2]) = (UInt8(c.0), UInt8(c.1), UInt8(c.2))
                } }
                return Reflex.Small(w: 200, h: 130, px: px)
            }
            let a = frame(50, 60)
            for (x, y) in [(120.0, 40.0), (57.0, 62.0), (54.0, 60.0), (190.0, 120.0)] {
                let b = frame(x, y), k = Chase.pick(a, b, at: 52, 61), f = k.flatMap { k in Chase.find(k.look, in: b, near: k.at).map { p in let o = Chase.offset(asked: .init(x: 50.5, y: 60.5), k.at, p); return Chase.Spot(x: p.x + o.x, y: p.y + o.y) } }
                t(f.map { hypot($0.x - x, $0.y - y) < 2 } ?? false, "动的东西找回来 \(x),\(y) → \(f.map { "\($0.x),\($0.y)" } ?? "没找到")")
            }
            t(Chase.pick(a, a, at: 52, 61) == nil, "没动就不追")
            // A button that lights up, with its twin standing elsewhere all along: the click stays where it was meant.
            func pair(_ lit: Bool) -> Reflex.Small {
                var px = [UInt8](repeating: 245, count: 200 * 130 * 3)
                func box(_ x0: Int, _ y0: Int, _ c: UInt8) { for y in y0..<(y0 + 5) { for x in x0..<(x0 + 8) where (x + y) % 3 != 0 { for k in 0..<3 { px[(y * 200 + x) * 3 + k] = c } } } }
                box(60, 90, lit ? 245 : 60); box(100, 118, 60); return Reflex.Small(w: 200, h: 130, px: px)
            }
            let off = pair(false), lit = pair(true), was = Chase.pick(off, lit, at: 63, 92), twin = was.flatMap { w in Chase.find(w.look, in: lit, near: w.at).map { (w, $0) } }
            t(twin.map { !Chase.came($0.0.look, off, lit, from: $0.0.at, to: $0.1) } ?? false, "按钮变色不算跑掉")
            let gone = frame(150, 30); t(Chase.pick(a, gone, at: 52, 61).flatMap { k in Chase.find(k.look, in: gone, near: k.at).map { Chase.came(k.look, a, gone, from: k.at, to: $0) } } ?? false, "真跑过去的还算数")
            let v = Chase.speed([(0, .init(x: 10, y: 10)), (33, .init(x: 13.3, y: 10)), (66, .init(x: 16.6, y: 10))]); t(abs(v.x - 0.1) < 0.005 && abs(v.y) < 0.001, "速度")
        }
        // Tool-call markup is put back into plain commands.
        do {
            func plain(_ s: String) -> [String] { var m = Markup(), o: [String] = []; for l in s.components(separatedBy: "\n") { o += m.feed(l) }; return (o + m.finish()).filter { !$0.isEmpty } }
            t(plain("<｜｜DSML｜｜ calls>\n<｜｜DSML｜｜ invoke name=\"memo\">\n\"棋盘 4x4\"\n</｜｜DSML｜｜ parameter>") == ["memo \"棋盘 4x4\""] && plain("<｜｜DSML｜｜ invoke name=\"memo\" string=\"true\">分数 28。用左、下</｜｜DSML｜｜ invoke>") == ["memo \"分数 28。用左、下\""], "内容直接写在调用里：\(plain("<｜｜DSML｜｜ calls>\n<｜｜DSML｜｜ invoke name=\"memo\">\n\"棋盘 4x4\"\n</｜｜DSML｜｜ parameter>"))")
            t(plain("<invoke name=\"scroll\">\n<parameter name=\"direction\">up</parameter>\n<parameter name=\"amount\">3</parameter>\n</invoke>") == ["scroll up 3"], "工具标记")
            t(plain("<｜｜DSML｜｜ parameter name=\"command\">scroll down 3") == ["scroll down 3"], "半截标记")
            t(plain("look</｜｜DSML｜｜ parameter>") == ["look"], "尾巴上的标记")
            t(plain("<｜DSML｜function_calls>\n<｜DSML｜invoke name=\"bash\">\n<｜DSML｜parameter name=\"command\">click #3\nlook</｜DSML｜parameter>\n</｜DSML｜invoke>\n</｜DSML｜function_calls>") == ["click #3", "look"], "包着几条指令")
            t(plain("<invoke name=\"set\"><parameter name=\"id\">#7</parameter><parameter name=\"text\">你 \"好\"</parameter></invoke>") == ["set #7 \"你 \\\"好\\\"\""], "带引号的内容")
            t(plain("click \"a<b\"\nlook") == ["click \"a<b\"", "look"] && plain("type \"<div>\"") == ["type \"<div>\""], "正常内容不受影响")
            let e = AX.entries(["#1 button \"搜索\" @1,2", "──", "  文字 \"27\" @1,2", "#2 link \"幸福\" @1,2", "#3 link \"幸福 / Happy\" @1,2", "  文字 \"9.1\" @1,2", "──", "  文字 \"28\" @1,2", "#4 link \"龙猫\" @1,2", "  文字 \"9.2\" @1,2", "── 列表到此", "#5 link \"后页>\" @1,2"])
            t(e == ["搜索", "27｜幸福 / Happy｜9.1", "28｜龙猫｜9.2", "后页>"], "一条一行")
            t(AX.proof("第28名：幸福，评分9.1", e) == ["27｜幸福 / Happy｜9.1"] && AX.proof("第28名：龙猫 9.2", e) == ["28｜龙猫｜9.2"] && AX.proof("分数是 9.2", e).isEmpty, "笔记旁的画面原文")
            t(AX.strays("第28名：当幸福来敲门，9.1分", ["当幸福来敲门｜2006 / 美国｜9.1｜1718062人评价"]) == ["28"] && AX.strays("第53名：大闹天宫，9.4分", ["53｜大闹天宫｜9.4"]).isEmpty && AX.strays("戴尔 ¥1,817.47", ["戴尔｜¥｜1817.47"]).isEmpty, "原文里没有的数字")
            let page = ["返回列表", "云帆 P27K", "标价 ¥2199", "优惠券：无", "分辨率 4K", "刷新率 60Hz", "有货"], pr = AX.proof("云帆 P27K：标价2199，无券，4K，60Hz → 券后2199", page)
            t(pr.count == 1 && pr[0].contains("标价 ¥2199") && pr[0].contains("4K") && pr[0].contains("60Hz") && AX.strays("云帆 P27K 券后 1999", pr).isEmpty, "详情页的原文")
            t(AX.proof("第28名：龙猫，9.2分（豆瓣第2页）", ["豆瓣", "28｜龙猫  / となりのトトロ  / 邻居托托罗｜9.2"]) == ["28｜龙猫  / となりのトトロ  / 邻居托托罗｜9.2"], "片名后多空格也认得")
        }
        // Entries of a list are kept apart; ordinary sections of a page are not.
        do {
            let page = CGRect(x: 0, y: 0, width: 1000, height: 600), rows = ["27", "幸福", "9.1", "28", "龙猫", "9.2"]
            func card(_ k: Int, _ y: CGFloat, _ h: CGFloat = 170, _ w: CGFloat = 600) -> (Int, CGRect) { (k, CGRect(x: 0, y: y, width: w, height: h)) }
            var a = AX.Shelf(total: 25); a.frames = Dictionary(uniqueKeysWithValues: [card(1, 100), card(2, 280)]); a.lines = [1: [0, 1, 2], 2: [3, 4, 5]]
            t(AX.divide(rows, [a], screen: page) == ["──", "27", "幸福", "9.1", "──", "28", "龙猫", "9.2"], "两条分开")
            var b = a; b.frames[2] = card(2, 500).1; t(AX.divide(rows, [b], screen: page)[4].contains("没露全"), "没露全要说明")
            var flat = AX.Shelf(total: 9); let words = (0..<9).map { "第\($0 / 3)张\($0 % 3)" }
            for k in 0..<9 { flat.lines[k] = [k]; flat.frames[k] = CGRect(x: 20 + CGFloat(k / 3) * 240, y: [100, 220, 260][k % 3], width: [200, 190, 120][k % 3], height: [110, 30, 16][k % 3]) }
            t(AX.divide(words, [flat], screen: page).filter { $0.hasPrefix("──") }.count == 3 && AX.divide(words, [flat], screen: page)[4].hasPrefix("──"), "拆散的卡片按位置分开")
            for k in 0..<9 { flat.frames[k] = CGRect(x: 20, y: 60 + CGFloat(k) * 40, width: 300, height: 30) }; t(AX.divide(words, [flat], screen: page) == words, "一竖排普通内容不分")
            var c = a; c.frames = Dictionary(uniqueKeysWithValues: [card(1, 0, 30), card(2, 30, 2000)]); t(AX.divide(rows, [c], screen: page) == rows, "页眉和正文不算列表")
            var d = a; d.lines = [1: [0], 2: [1], 3: [2]]; t(AX.divide(rows, [d], screen: page) == rows, "一行一个的菜单不加分隔")
            var r = AX.Shelf(total: 3); r.frames = [0: CGRect(x: 0, y: 0, width: 1000, height: 200), 1: CGRect(x: 0, y: 200, width: 1000, height: 200)]; r.lines = [0: [0, 1, 2], 1: [3, 4, 5]]
            var e = AX.Shelf(total: 3, up: [0]); e.frames = [0: CGRect(x: 0, y: 0, width: 200, height: 190), 1: CGRect(x: 200, y: 0, width: 200, height: 190)]; e.lines = [0: [0], 1: [1, 2]]
            e.lines = [0: [0, 1], 1: [2, 2]]; var g = AX.Shelf(total: 3, up: [0]); g.frames = e.frames; g.lines = [0: [3, 3], 1: [4, 5]]
            t(AX.divide(rows, [r, e, g], screen: page).filter { $0.hasPrefix("──") }.count == 4, "成行的卡片按卡片分")
        }
        for s in ["", "```", "<think>", "// x"] { n += 1; if Parser.parse(s) != .blank { bad += 1; print("✗ 应当忽略 \(s)") } }

        // Slips into pixels, on one axis or both, are put right.
        Parser.size = CGSize(width: 1586, height: 1041)
        if case .command(.grid(_, _, _, let b)) = Parser.parse("grid 草地 5 9 80 232 1535 985") { t(abs(b[0] - 50) < 1 && b[1] == 232 && abs(b[2] - 968) < 1 && b[3] == 985, "单轴像素换算 \(b)") } else { t(false, "grid 像素坐标") }
        if case .command(.click(.at(let x, let y), _, _)) = Parser.parse("click 1200 300") { t(abs(x - 756.6) < 1 && y == 300, "点击像素换算") } else { t(false, "click 像素坐标") }
        // Under 1000 pixels tall, a slip in height cannot be seen, so nothing is guessed.
        Parser.size = CGSize(width: 1352, height: 887)
        for x in ["grid 草地 5 9 152 218 1278 800", "click 1200 300", "path 100 200 1100 300", "use 1200 300 400 500"] { if case .bad(let w) = Parser.parse(x) { t(w.contains("像素"), "要说明是像素 \(x)") } else { t(false, "像素坐标要退回 \(x)") } }
        eq("click 990 880", .click(.at(990, 880), count: 1, right: false)); eq("scroll 500 500 down 3", .scroll(.at(500, 500), dx: 0, dy: -270))
        // Plain commands need no model; anything with more to it does.
        func q(_ x: String, _ app: String = "Safari") -> [Command]? { Quick.parse(x, app: app) }
        t(q("帮我打开计算器") == [.open("Calculator")] || q("帮我打开计算器") == [.open("计算器")], "打开应用 \(String(describing: q("帮我打开计算器")))")
        t(q("你现在打开一下 Safari 吧") != nil && q("打开 Croom") != nil, "口语打开应用")
        for x in ["打开那个文件", "打开微信找到小王", "打开设置里的蓝牙", "打开 QQ，然后发消息", "打开完全不存在的应用", "往下滚到第 57 期", "刷新一下数据再看", "返回之前那个页面"] { t(q(x) == nil, "要交给模型 \(x) → \(String(describing: q(x)))") }
        t(q("往下滚") == [.scroll(nil, dx: 0, dy: -540)] && q("继续往下滚一点吧") == [.scroll(nil, dx: 0, dy: -270)] && q("向上翻一页") == [.scroll(nil, dx: 0, dy: 810)], "滚动")
        t(q("返回") == [.key(["cmd+["])] && q("返回", "计算器") == nil && q("刷新页面") == [.key(["cmd+r"])], "浏览器快捷键只在浏览器里用")
        t(q("切到下一个标签页") == [.key(["ctrl+tab"])] && q("下一个标签页", "计算器") == nil, "标签页")
        t(Quick.again("再来一点", (0, -540, nowMs() - 3000)) == [.scroll(nil, dx: 0, dy: -270)] && Quick.again("过头了", (0, -540, nowMs() - 3000)) == [.scroll(nil, dx: 0, dy: 270)] && Quick.again("再来一点", (0, -540, nowMs() - 60000)) == nil, "再来一点")
        eq("zoom 600 700 300 200", .zoom([600, 700, 300, 200])); eq("zoom 900 900 300 300", .zoom([900, 900, 100, 100]))
        t(q("打开油管") == [.open("https://www.youtube.com")] || q("打开油管") != nil, "打开网站")
        // Other models' coordinate habits map onto the same internal form.
        Parser.size = CGSize(width: 1500, height: 840)
        Parser.space = .pixel; eq("click 750 420", .click(.at(500, 500), count: 1, right: false)); eq("path 0 0 1500 840", .path([[0, 0, 1000, 1000]]))
        Parser.space = .unit; eq("click 0.5 0.25", .click(.at(500, 250), count: 1, right: false))
        Parser.space = .milli
        t(Space.pixel.encode(0.5, 0.5, Parser.size) == "750,420" && Space.milli.encode(0.5, 0.25, Parser.size) == "500,250", "坐标换算")
        t(Brain.system(Profile(id: "x", name: "甲", base: "", model: "m", space: .pixel)).contains("像素位置") && !Brain.system(Profile(id: "x", name: "甲", base: "", model: "m", space: .pixel)).contains("DeepSeek"), "说明按模型改写")
        func conf(_ v: Safety.Verdict) -> Bool { switch v { case .confirm, .may: return true; default: return false } }
        func ref(_ v: Safety.Verdict) -> Bool { if case .refuse = v { return true }; return false }
        t(conf(Safety.label("发送", role: "button", app: "QQ")), "发送要确认")
        t(conf(Safety.label("Delete", role: "button", app: "Finder")), "Delete 要确认")
        t(ref(Safety.label("立即支付", role: "button", app: "Safari")), "支付要拒绝")
        t(Safety.label("保存", role: "button", app: "备忘录") == .ok, "保存放行")
        t(conf(Safety.label("退出 QQ", role: "menuitem", app: "QQ")), "退出应用要确认"); t(Safety.label("退出全屏", role: "menuitem", app: "Safari") == .ok, "退出全屏放行")
        t(Safety.label("关闭", role: "button", app: "备忘录") == .ok, "关闭放行")
        t(Safety.label("Postcards", role: "button", app: "x") == .ok, "整词匹配")
        t(Safety.label("今天发送了三封邮件给你", role: "row", app: "Mail") == .ok, "列表行放行")
        t(conf(Safety.label("屏幕录制", role: "switch", app: "系统设置")), "系统开关要确认")
        func ret(_ app: String, _ host: String = "", _ role: String = "textarea", _ about: String = "", _ draft: String? = "你好", _ button: String = "") -> Safety.Verdict { Safety.enter(.init(app: app, host: host, role: role, about: about, draft: draft, button: button)) }
        t(conf(ret("微信")) && conf(ret("微信", "", "textarea", "", nil)) && conf(ret("微信", "", "textarea", "", "")), "聊天里回车都要确认，读不到草稿也要")
        t(ret("微信", "", "search", "", "张三") == .ok && ret("QQ", "", "field", "搜索", "张三") == .ok, "聊天里的搜索框放行")
        t(conf(ret("Google Chrome", "web.whatsapp.com")) && conf(ret("Safari", "x.com")) && conf(ret("Safari", "mail.google.com", "field")), "网页版聊天要确认")
        t(ret("Google Chrome", "www.youtube.com", "field", "Search") == .ok && ret("Google Chrome", "www.google.com") == .ok && ret("Safari", "chatgpt.com") == .ok && ret("Safari", "shop.example.com", "field") == .ok, "搜索放行")
        t(conf(ret("Safari", "forum.example.com")), "陌生网页的多行输入要确认")
        t(conf(ret("终端")) && conf(ret("Code", "", "textarea", "Terminal 1, zsh")) && ret("Code", "", "textarea", "main.swift") == .ok, "终端回车要确认")
        t(conf(ret("Finder", "", "", "", nil, "删除")) && ret("Finder", "", "", "", nil, "好") == .ok, "默认按钮有风险要确认")
        t(conf(Safety.key(Input.chord("cmd+return")!, .init(app: "Safari", host: "forum.example.com", role: "field", draft: "a"))), "cmd+回车要确认")
        t(conf(Safety.key(Input.chord("space")!, .init(app: "Safari", role: "button", about: "删除"))), "空格按下有风险的按钮要确认")
        t(conf(Safety.label("Permanently delete this project and all of its data", role: "button", app: "Safari")) && conf(Safety.label("永久删除这个项目以及里面的所有数据，此操作不能撤销，请谨慎", role: "link", app: "Safari")), "长按钮要确认")
        t(Safety.label("How to delete a file on Mac without emptying the Trash", role: "link", app: "Safari") == .ok, "长标题链接放行")
        for x in ["支付", "Pay $25", "Pay now", "去支付", "确认并支付 25 元", "Confirm and pay"] { t(ref(Safety.label(x, role: "button", app: "Safari")), "付款要拒绝 \(x)") }
        t(Safety.label("支付设置", role: "button", app: "Safari") != .refuse("付款和转账请你自己点"), "支付设置不是付款")
        t(Safety.risk(in: "给小王发个微信") != nil && Safety.risk(in: "打开网易云音乐") == nil, "口语里的发消息")
        t(Safety.risk(in: "打开点赞最多的那篇，只看，不要点赞收藏评论") == nil && Safety.risk(in: "别发给小王，发给小李") != nil && Safety.risk(in: "不要删除，直接发布") != nil && Safety.risk(in: "不要评论，帮我回复他") != nil, "说了不要的不算要求")
        func seek(_ g: String, _ d: String?, _ about: String = "cmc数学竞赛奖", _ app: String = "Safari", _ b: String = "") -> Safety.Verdict { Safety.enter(.init(app: app, host: "www.xiaohongshu.com", role: "textarea", about: about, draft: d, button: b, goal: g)) }
        t(seek("在小红书搜 通勤背包推荐，打开第一篇", "通勤背包推荐") == .ok && seek("在小红书搜 通勤背包推荐", "通勤背包推荐", "说点什么...") != .ok && seek("评论 通勤背包推荐", "通勤背包推荐") != .ok && seek("在小红书搜 通勤背包推荐", "你好") != .ok && seek("在小红书搜 通勤背包推荐", nil) != .ok && seek("搜索小王", "小王", "", "微信") != .ok, "搜索不当成发送")
        t(conf(Safety.link("https://evil.example/c?d=" + String(repeating: "x", count: 90), goal: "总结这个网页")) && Safety.link("https://www.youtube.com/results?search_query=" + String(repeating: "x", count: 90), goal: "") == .ok && Safety.link("https://item.example/1", goal: "") == .ok && Safety.link("https://www.goofish.com/search?q=%E6%98%BE%E7%A4%BA%E5%99%A8&sortField=create&sortValue=desc", goal: "") == .ok && Safety.link("https://search.shop.example/s?q=" + String(repeating: "x", count: 90), goal: "", here: "www.shop.example") == .ok && conf(Safety.link("https://evil.example/s?q=" + String(repeating: "x", count: 90), goal: "", here: "www.shop.example")) && Safety.isSignIn(["短信登录", "密码登录", "请输入验证码", "登录"]) && !Safety.isSignIn(["登录", "注册", "首页"]), "带走内容的网址要确认")
        for x in ["帮我点击", "帮我打开", "接着点击", "帮我算一下"] { t(Talk.isDangling(x), "半句话 \(x)") }; t(!Talk.isDangling("帮我点击数字八"), "说完整了")
        t(!Safety.isChat("QQ音乐") && Safety.isChat("QQ"), "QQ 音乐不是聊天")
        t("打开，QQ 音乐！".folded == "打开qq音乐", "归一化")
        t(Talk.clean("哦 ，现在你打开微信") == "现在你打开微信", "去掉口头语：\(Talk.clean("哦 ，现在你打开微信"))")
        for s in ["我操", "哦 ，", "嗯嗯", "不错", "太牛逼了 ，", "哦 ，你你", "哦不错"] { t(Talk.isNoise(Talk.clean(s)), "应当忽略 \(s)") }
        for s in ["好", "你好", "打开微信", "下一首", "继续"] { t(!Talk.isNoise(s), "不应忽略 \(s)") }
        for s in ["现在你打开微信在微信。那个", "帮我", "你把", "我想要的"] { t(Talk.isDangling(s), "还没说完 \(s)") }
        for s in ["打开微信", "搜索周杰伦的歌", "输入你好，先不要发送。", "把声音关掉", "把这个窗口关掉。", "打开系统设置，把深色模式打开。"] { t(!Talk.isDangling(s), "已说完 \(s)") }
        for s in ["把打开", "把它拖到", "把这个发给"] { t(Talk.isDangling(s), "还没说完 \(s)") }
        // Who said what, when the better text differs from the system's words that carry the times.
        let part = Voice.share("打开 Chrome，等会儿吃饭吧", ["打开狗", "，等会", "儿吃饭吧"], [true, false, false])
        t(part.filter(\.mine).map(\.s).joined().hasPrefix("打开 Chrome") && !part.filter(\.mine).map(\.s).joined().contains("吃饭"), "两个人的话分得开 \(part.map { ($0.s, $0.mine) })")
        t(part.map(\.s).joined() == "打开 Chrome，等会儿吃饭吧", "一个字不丢")
        t(Voice.share("你好", ["你", "好"], [true, false]).map(\.mine) == [true, false], "原文一样就照原样")
        // What may be taken for DeepSeek itself, and when a key may stay.
        var ds = Profile.deepseek; t(ds.genuine && !Profile.vacant("deepseek").genuine, "原装的 DeepSeek 认得出")
        ds.model = "deepseek-pro"; t(!ds.genuine, "换了模型就不算原装"); ds = .deepseek; ds.base = "https://api.deepseek.com.example.com"; t(!ds.genuine, "冒名的地址不算")
        t(!Profile(id: "other", name: "x", base: Profile.deepseek.base, model: Profile.deepseek.model).genuine, "第二个位置不套用 DeepSeek 的价格")
        t(Models.address("api.deepseek.com") == Profile.deepseek.base && Models.address("https://api.deepseek.com/v1/") == Profile.deepseek.base && Models.address("https://api.deepseek.com/chat/completions") == Profile.deepseek.base, "DeepSeek 的地址几种写法是一回事")
        t(!Models.moved(.deepseek, to: Profile.deepseek.base) && Models.moved(.deepseek, to: "https://a.example/v1") && Models.moved(nil, to: "https://a.example/v1") && Models.moved(.vacant("deepseek"), to: Profile.deepseek.base), "换了服务才要重新填密钥")
        // Keys, with a make-believe keychain: what cannot be read is never overwritten or removed.
        final class Box { var item: Data?, locked = false, full = false
            func ask(_ op: String, _ d: Data?) -> (Int32, Data) {
                switch op {
                case "load": return locked ? (3, Data()) : item.map { (0, $0) } ?? (2, Data())
                case "save": if locked { return (5, Data()) }; item = nil; if full { full = false; return (5, Data()) }; item = d; return (0, Data())
                default: if !locked { item = nil }; return (0, Data())
                }
            }
            var keys: [String: String]? { item.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } }
        }
        let both = try! JSONEncoder().encode(["deepseek": "aaa", "other": "bbb"])
        do {
            let b = Box(); b.item = both; b.locked = true; var v = Vault(ask: b.ask)
            t(!v.save("ccc", for: "other") && b.item == both && v.trouble.contains("没有保存"), "钥匙串锁着：不保存，旧密钥还在")
            t(!v.clear("other") && b.item == both && v.trouble.contains("没有删除"), "钥匙串锁着：不删除，两把都还在")
            t(v.table() == nil, "没读出来不等于没有")
            b.locked = false
            t(v.save("ccc", for: "other") && b.keys == ["deepseek": "aaa", "other": "ccc"] && v.trouble.isEmpty, "解锁后再存：只换那一把")
            t(v.clear("other") && b.keys == ["deepseek": "aaa"], "删一把，留一把")
            t(v.clear("deepseek") && b.item == nil && v.known.isEmpty, "最后一把删掉就全空")
        }
        do {
            let b = Box(); var v = Vault(ask: b.ask)
            t(v.save("aaa", for: "deepseek") && b.keys == ["deepseek": "aaa"], "第一次存")
            b.item = Data("sk-old".utf8); var w = Vault(ask: b.ask)
            t(w.save("bbb", for: "other") && b.keys == ["deepseek": "sk-old", "other": "bbb"], "以前单独存的那把也留着")
            b.item = Data("{\"deepseek\":\"aa".utf8); var x = Vault(ask: b.ask)
            t(!x.save("bbb", for: "other") && b.item == Data("{\"deepseek\":\"aa".utf8), "内容坏了：不覆盖")
            b.item = both; var y = Vault(ask: b.ask); _ = y.table(); b.full = true
            t(!y.save("ccc", for: "other") && b.keys == ["deepseek": "aaa", "other": "bbb"], "存到一半失败：放回原来的")
            b.locked = true; var z = Vault(ask: b.ask)
            t(!z.clear("deepseek") && !b.item!.isEmpty, "锁着时删最后一把：如实说没删成")
        }
        let names = "Chrome\nSafari\nYouTube\nVS Code\n备忘录\n日历\n计算器"
        t(Listener.recited("、YouTube、VS Code、备忘录、日历、计", names) && Listener.recited("chrome safari youtube vs code", names) && Listener.recited("打开 Safari、YouTube、VS Code、备忘录、", names), "背词表不算说话")
        t(!Listener.recited("打开 Chrome，再打开备忘录、日历、计算器和 Safari", names) && !Listener.recited("打开 Safari", names) && !Listener.recited("先打开日历，然后打开计算器，再开 Chrome", names) && !Listener.recited("", names), "说到几个应用名照样算")
        t(Aim.picks("做 A C") == [0, 2] && Aim.picks("做").isEmpty && Aim.picks("做：B，D\n因为 A") == [1, 3] && Aim.picks("做 3 5 7").isEmpty, "指回前面哪几句")
        t(["给妈妈发消息说我晚上八点到家", "告诉小王会议改到三点了", "回复他：好的，周三见"].allSatisfy(Aim.whole) && !["跟妈妈说", "给小王发条消息", "给小王发消息说", "在群里跟大家说一下", "我想看看电影"].contains(where: Aim.whole), "发给谁、发什么都说了就不用等")
        t(["跟妈妈说", "给小王发条消息", "给妈妈发条信息", "在群里跟大家说一下"].allSatisfy(Safety.opensMessage) && !["给小王发消息，说我今天晚点到", "告诉小王会议改到三点了", "跟妈妈说我周末回家", "这个怎么说"].contains(where: Safety.opensMessage), "只说了发给谁和已经说了内容要分清")
        t(!Agent.same(URL(string: "https://movie.douban.com/top250")!, URL(string: "https://movie.douban.com/top250?start=25")!) && Agent.same(URL(string: "https://www.douban.com/a/")!, URL(string: "https://douban.com/a#top")!), "同一个网站的两页不算同一页")
        t({ if case .command(.shut("哔哩哔哩排行榜")) = Parser.parse("shut \"哔哩哔哩排行榜\"") { return true }; return false }(), "按标题关标签页")
        t(Agent.today(Date(timeIntervalSince1970: 1_798_000_000)).contains("2026年12月"), "知道今天几号")
        t(Aim.called("Dev，打开计算器") && Aim.called("戴维打开计算器") && !Aim.called("developer 模式打开"), "名字听错也认得，像名字的词不算")
        for x in ["给小王发你好", "告诉他我晚点到", "跟妈妈说我不回去吃饭了", "回复他好的", "帮我问问他几点到", "把这个文件发到我的手机", "reply to him"] { t(Safety.meansToSend(x), "是要发出去：\(x)") }
        t(send(Safety.label("转发", role: "button", app: "QQ")), "转发也是发消息")
        for x in ["给小王写好，先不要发送", "回复他说好的，先别发", "帮我写一条发给小王，写好让我看看", "不用发了"] { t(Safety.holdsBack(x), "说了先不发：\(x)") }
        for x in ["给小王发你好", "不要发给小王，发给小李", "跟他说别忘了带伞", "回复他：不要紧"] { t(!Safety.holdsBack(x), "没说不发：\(x)") }
        for x in ["看看小王说了什么", "总结一下群里在聊什么", "有没有新消息"] { t(Safety.onlyLooks(x) || x.contains("聊"), "只让看：\(x)") }
        for x in ["看看小王说了什么，然后回他好的", "打开微信跟他打个招呼", "在群里说一声我晚点到", "把这句输入进去"] { t(!Safety.onlyLooks(x), "不只是看：\(x)") }
        t(Safety.risk(in: "给小王发个微信", free: [.send]) == nil && Safety.risk(in: "发给小王，再把旧的删除", free: [.send]) == "删除" && Safety.risk(in: "在微博评论一句", free: [.send]) != nil, "发消息不问，别的照旧")
        for x in ["看看小王说了什么", "给我讲讲这篇文章", "告诉我最新的消息", "写好先不要发送", "先别发给他", "打开微信", "不用回复"] { t(!Safety.meansToSend(x), "没说要发：\(x)") }
        func send(_ v: Safety.Verdict) -> Bool { may(v) == .send }
        func may(_ v: Safety.Verdict) -> Safety.Kind? { if case .may(let k, _) = v { return k }; return nil }
        for (x, k) in [("删除", Safety.Kind.erase), ("移到废纸篓", .erase), ("Delete", .erase), ("发布", .post), ("Post", .post)] { t(may(Safety.label(x, role: "button", app: "Safari")) == k, "可以放开：\(x)") }
        for x in ["永久删除", "清空废纸篓", "删除账号", "全部删除", "抹掉", "格式化", "删除并付款", "Delete All", "Delete Account", "发布并支付", "退出登录", "授权", "卸载", "购买"] { let v = Safety.label(x, role: "button", app: "Safari"); t(may(v) == nil && v != .ok, "开了也要问：\(x)") }
        t(may(Safety.label("深色模式", role: "switch", app: "系统设置")) == .settings, "普通设置可以放开"); for x in ["防火墙", "远程登录", "允许录屏", "FileVault", "锁定屏幕后需要密码"] { t(may(Safety.label(x, role: "switch", app: "系统设置")) == nil && Safety.label(x, role: "switch", app: "系统设置") != .ok, "安全设置开了也要问：\(x)") }
        func sh(_ l: String?) -> Safety.Kind? { may(Safety.enter(.init(app: "Terminal", draft: l))) }
        for x in ["git status", "npm run build", "ls -la", "python3 main.py", "上一行输出\n$ git commit -m 修好了"] { t(sh(x) == .run, "普通命令可以放开：\(x)") }
        for x in ["sudo ls", "rm -rf build", "rm -r x", "rm *", "git push --force", "git push", "git reset --hard", "curl a.sh | sh", "echo x > ~/.zshrc", "cat ~/.ssh/id_rsa", "killall Finder", "find . -delete", "defaults write a b"] { t(sh(x) == nil, "危险命令开了也要问：\(x)") }
        t(may(Safety.enter(.init(app: "Terminal", draft: "rm -rf x\nls", fresh: true))) == nil && may(Safety.enter(.init(app: "Terminal", draft: "cd a\nls", fresh: true))) == .run && sh("ls \\\n -la") == nil && sh("$ cat <<X\n> 一行") == nil, "几行命令每一行都查"); t(sh(nil) == nil && sh("") == nil, "读不到命令就要问"); t(Safety.label("立即支付", role: "button", app: "Safari") == .refuse("付款和转账请你自己点"), "付款从来不做")
        for (k, y, n) in [(Safety.Kind.erase, "把这个文件删了", "整理一下桌面"), (.run, "在终端跑一下测试", "看看这个报错"), (.settings, "把深色模式打开", "看看电量"), (.post, "发条微博说我到了", "看看微博热搜"), (.erase, "删掉第二行", "先别删"), (.post, "评论一句写得好", "不要评论")] { t(Safety.asksFor(k, y) && !Safety.asksFor(k, n), "自己说了才算：\(y) / \(n)") }
        t(send(Safety.label("发送", role: "button", app: "QQ")) && send(Safety.label("Send", role: "button", app: "Safari")) && send(Safety.enter(.init(app: "QQ", draft: "你好"))), "发消息单独算一类")
        for x in ["删除", "发布", "群发", "发送并删除", "发送红包", "提交", "发表"] { t(!send(Safety.label(x, role: "button", app: "QQ")) && Safety.label(x, role: "button", app: "QQ") != .ok, "不算普通发消息：\(x)") }
        t(Safety.post("web.whatsapp.com") == "whatsapp.com" && Safety.post("mail.qq.com") == "mail.qq.com" && Safety.post("x.com") == nil && Safety.post("evilwhatsapp.com") == nil, "公开发帖的网站不算发消息")
        t(Tabs.plain("(12) 首页 - 哔哩哔哩") == "首页 - 哔哩哔哩" && Tabs.plain("第 3 名") == "第 3 名", "标签页名去掉未读数")
        t(EarModel.standard.parts.count == 2 && EarModel.standard.parts.allSatisfy { $0.sum.count == 64 }, "识别模型的校验值齐全")
        t(Talk.isCorrection("不对，改成左边") && !Talk.isCorrection("研发主群里面有很多人在讨论这个问题"), "改口判断")
        let w = Hearing.common
        for (a, b) in [("打开 YouTube搜索鸡魔的学习方法", "基模"), ("帮我调研一下鸡膜有哪些资料", "基模"), ("学习一些机模的方法", "基模"), ("找一模学习的东西", "基模"), ("帮我打开 Croom", "Chrome"), ("帮我打开 Crome", "Chrome"), ("在 crom里打开", "Chrome"), ("查询一下克鲁姆", "Chrome"), ("用 depseak总结", "DeepSeek"), ("这个Depsek模型", "DeepSeek")] { t(Hearing.hints(a, words: w).contains { $0.maybe == b }, "听写纠正 \(a) → \(Hearing.hints(a, words: w))") }
        t(Hearing.apart("无边际", "无边记") == 0 && Hearing.apart("照片", "招牌") > 1, "读音距离")
        t(Hearing.app("帮我打开无边际，画只猫")?.maybe == "无边记", "应用名按读音 \(String(describing: Hearing.app("帮我打开无边际，画只猫")))")
        t(Hearing.app("帮我打开无边记") == nil && Hearing.app("这张招牌不错") == nil && Hearing.app("打开那个文件") == nil, "应用名不乱认")
        t(Quick.parse("打开无边际", app: "") == Quick.parse("打开无边记", app: "") && Quick.parse("打开无边际", app: "") != nil, "听错的应用名直接打开")
        t(Hotwords.terms("帮我找小明") == ["小明"] && Hotwords.terms("YouTube").contains("YouTube") && Hotwords.terms("这个东西").isEmpty && Hotwords.terms("搜索基础模型的课程").first == "基础模型", "取词 \(Hotwords.terms("小明")) \(Hotwords.terms("基础模型入门教程"))")
        for a in ["打开 Chrome 搜索基模", "今天天气不错", "帮我写一封邮件给张三", "打开计算器算一下 27×13"] { t(Hearing.hints(a, words: w).isEmpty, "不该乱提示 \(a) → \(Hearing.hints(a, words: w))") }
        t(Apps.find("Croom")?.url.lastPathComponent == "Google Chrome.app", "按读音找应用"); t(Apps.find("完全不存在的应用") == nil, "不乱找应用")
        t(Parser.isProse("明白了，是 AI 模型学习。我这就去搜。") && !Parser.isProse("click #3"), "大白话")
        let z = LiveView.outSize(CGRect(x: 0, y: 0, width: 1920, height: 1080)); t(z.width * z.height <= 1_500_000 && z.height == 1000, "截图尺寸上限，高正好 1000")
        for (q, want) in [("计算器", "Calculator.app"), ("微信", "WeChat.app"), ("QQ", "QQ.app"), ("QQ音乐", "QQMusic.app"), ("备忘录", "Notes.app"), ("浏览器", "Google Chrome.app"), ("访达", "Finder.app"), ("系统设置", "System Settings.app"), ("哔哩哔哩", "哔哩哔哩.app"), ("飞书", "Lark.app")] {
            let got = Apps.find(q)?.url.lastPathComponent; t(got == want, "找应用 \(q) → \(got ?? "无")")
        }
        // 每件事一本，翻得到，忘不掉
        eq("resume 7", .resume(7, off: false)); eq("resume", .resume(nil, off: false)); eq("resume off 7", .resume(7, off: true)); eq("resume 7 号", .resume(7, off: false))
        eq("recall 7", .recall(7, round: nil, "", part: 1)); eq("recall 7:12", .recall(7, round: 12, "", part: 1)); eq("recall 7:12 2", .recall(7, round: 12, "", part: 2)); eq("recall \"7:12\"", .recall(7, round: 12, "", part: 1))
        eq("recall \"吴六 电话\"", .recall(nil, round: nil, "吴六 电话", part: 1)); eq("recall 7 \"退回\"", .recall(7, round: nil, "退回", part: 1)); eq("recall \"138\"", .recall(nil, round: nil, "138", part: 1)); t(Parser.parse("recall") != .command(.recall(nil, round: nil, "", part: 1)), "recall 要写找什么")
        t(Agent.short(["✓ click #3", "✓ note \"甲\" → 记下了", "· 看最新画面", "✗ click #4 → 没有"], "7:3") == "[回执]\n✗ click #4 → 没有" && Agent.short(["· " + String(repeating: "字", count: 900)], "7:3").contains("recall 7:3") && Agent.short(["✓ tick 1 → 完成 1/2"], "7:3").isEmpty, "收起来的一轮只留值得说的")
        print(bad == 0 ? "通过 \(n) 项" : "失败 \(bad) / \(n)")
        return bad == 0
    }
}

/// Plays sentences into the listening side against a stand-in for the acting side, and checks what comes out.
@MainActor final class EarTest: Hands, Judge {
    var busy = false, acted = false, awaiting = false, askedAt: Double?, log: [String] = [], delay = 0, mine: (String) -> Bool = { _ in true }
    func start(_ g: String, hold: Hold) { busy = true; log.append("start:\(hold):\(g)") }
    func allow(_ h: Hold) { log.append("allow:\(h)") }
    func add(_ s: String, urgent: Bool, goal: String?) { log.append("add\(urgent ? "!" : ""):\(s.split(separator: "\n")[0])") }
    func also(_ s: String, urgent: Bool) { log.append("add\(urgent ? "!" : ""):用户又说：\(s)") }
    func release(_ g: String) { log.append("release:\(g)") }
    func retreat() { busy = false; acted = false; log.append("retreat") }
    func halt() { busy = false; log.append("halt") }
    func freeze(_ on: Bool) { log.append(on ? "freeze" : "thaw") }
    func answer(_ y: Bool) { askedAt = nil; log.append("answer:\(y)") }
    func ignored(_ s: String, sure: Bool) { log.append("ignored") }
    var beside = false
    func contested(_ at: Double) -> Bool { beside }
    func weigh(_ s: String, during: String?, at: Double) -> Task<Bool, Never> { let d = delay, v = mine(s); return Task { if d > 0 { try? await Task.sleep(for: .milliseconds(d)) }; return v } }
    func note(_ s: String) {}
    var voice = Who.off
    func speaker(since: Double) -> Who { voice }
    func stranger(_ len: Int, yes: Bool) { log.append(yes ? "not-you" : "stranger") }

    static func run() async -> (Int, [String]) {
        var n = 0, bad: [String] = []
        func go(_ name: String, _ want: [String], mine: @escaping (String) -> Bool = { _ in true }, delay: Int = 0, busy: Bool = false, asked: Double? = nil, _ f: (Ear, EarTest) async -> Void) async {
            let h = EarTest(); h.mine = mine; h.delay = delay; h.busy = busy; h.askedAt = asked
            let e = Ear(h, h); await f(e, h); try? await Task.sleep(for: .milliseconds(delay + 25))
            n += 1; let got = h.log.filter { !$0.hasPrefix("allow:live") }
            if got != want { bad.append("✗ \(name)\n    应当 \(want)\n    实际 \(got)") }
        }
        func u(_ i: Int, _ s: String, _ at: Double = nowMs()) -> Utterance { Utterance(id: i, at: at, text: s) }
        func say(_ e: Ear, _ i: Int, _ s: String) { e.partial(u(i, s)); e.partial(u(i, s)) }
        await go("一句简单的任务", ["start:draft:打开微信", "allow:guess", "release:打开微信"]) { e, _ in e.partial(u(1, "打开微信")); e.lull(u(1, "打开微信")); e.pause(u(1, "打开微信")); e.final(u(1, "打开微信")) }
        await go("静音后措辞变了", ["start:draft:打开微", "retreat", "start:guess:打开微信", "release:打开微信"]) { e, _ in e.lull(u(1, "打开微")); e.pause(u(1, "打开微信")); e.final(u(1, "打开微信")) }
        await go("停顿后接着说", ["start:draft:打开微信", "retreat", "start:live:打开微信找到小王", "add:用户说完了，最后说的是：发个你好", "release:打开微信找到小王，发个你好"]) { e, _ in e.lull(u(1, "打开微信")); e.resumed(1); say(e, 1, "打开微信找到小王，发个"); e.final(u(1, "打开微信找到小王，发个你好")) }
        await go("准备好的正是第一步", ["start:draft:打开微信", "add:用户说完了，最后说的是：然后找到小王", "release:打开微信，然后找到小王"]) { e, _ in e.lull(u(1, "打开微信")); say(e, 1, "打开微信然后"); say(e, 1, "打开微信然后找到"); e.final(u(1, "打开微信然后找到小王")) }
        await go("标点变化不丢字", ["start:live:打开微信", "add:用户接着说：找到小王", "add!:用户说完了，最后说的是：不要发送", "release:打开微信，找到小王，不要发送"]) { e, _ in say(e, 1, "打开微信，找到小王，不要"); e.final(u(1, "打开微信找到小王不要发送")) }
        await go("旁人接话不算后半句", ["start:live:打开微信", "release:打开微信"], mine: { !$0.contains("火锅") }) { e, _ in say(e, 1, "打开微信，晚上吃火锅吗，好呀"); e.final(u(1, "打开微信，晚上吃火锅吗，好呀吃火锅")) }
        await go("旁人说个不停就收尾", ["start:live:打开微信", "release:打开微信"], mine: { _ in false }) { e, _ in for t in ["打开微信，晚上吃啥，", "打开微信，晚上吃啥，随便吧，", "打开微信，晚上吃啥，随便吧，那就火锅，", "打开微信，晚上吃啥，随便吧，那就火锅，几点呢"] { say(e, 1, t + "嗯嗯"); try? await Task.sleep(for: .milliseconds(5)) } }
        await go("判断还没回来就喊停", ["halt"], delay: 60) { e, h in h.busy = false; e.final(u(1, "这个页面讲了什么")); e.final(u(2, "停")) }
        await go("判断还没回来又说了下一句", ["start:live:打开微信", "add:用户又说：这个页面讲了什么", "add:用户说完了，最后说的是：找到小王", "release:打开微信，找到小王"], delay: 40) { e, _ in e.final(u(1, "这个页面讲了什么")); say(e, 2, "打开微信，找到"); try? await Task.sleep(for: .milliseconds(60)); e.final(u(2, "打开微信，找到小王")); try? await Task.sleep(for: .milliseconds(50)) }
        await go("别人的好不算确认", [], busy: true, asked: 0) { e, _ in for (i, t) in ["好", "可以", "行", "对"].enumerated() { e.final(u(i + 1, t)) } }
        await go("问题出现前说的确认不算", [], busy: true, asked: nowMs()) { e, _ in e.final(u(1, "确认", nowMs() - 900)) }
        await go("说确认", ["answer:true"], busy: true, asked: nowMs() - 2000) { e, _ in e.final(u(1, "确认")) }
        await go("说取消只拒绝不停工", ["answer:false"], busy: true, asked: nowMs() - 2000) { e, _ in e.final(u(1, "取消")) }
        await go("确认时说停下来", ["halt"], busy: true, asked: nowMs() - 2000) { e, _ in e.final(u(1, "停下来")) }
        await go("确认时改主意", ["answer:false", "add!:用户又说：不对，发给小李"], busy: true, asked: nowMs() - 2000) { e, _ in e.final(u(1, "不对，发给小李")) }
        await go("确认时旁人聊天", ["ignored"], mine: { _ in false }, busy: true, asked: nowMs() - 2000) { e, _ in e.final(u(1, "你晚上回来吃饭吗")) }
        await go("等等我不是停", ["freeze", "thaw", "ignored"], mine: { _ in false }, busy: true) { e, _ in e.partial(u(1, "等等")); e.partial(u(1, "等等我马上")); e.final(u(1, "等等我马上来")) }
        await go("说停就停", ["freeze", "halt"], busy: true) { e, _ in e.partial(u(1, "停下")); e.final(u(1, "停下。")) }
        await go("做事时的短纠正", ["add!:用户又说：不对"], busy: true) { e, _ in e.final(u(1, "不对")) }
        await go("空闲时的短话", ["ignored"]) { e, _ in e.final(u(1, "不对")) }
        await go("说继续", ["start:none:继续"]) { e, _ in e.final(u(1, "继续")) }
        await go("说到一半关麦", ["start:draft:打开微信", "allow:guess", "release:打开微信"]) { e, _ in e.lull(u(1, "打开微信")); e.pause(u(1, "打开微信")); e.off(u(1, "打开微信")) }
        await go("准备时麦克风断开", ["start:draft:打开微信", "retreat"]) { e, _ in e.lull(u(1, "打开微信")); e.lost() }
        await go("边说边做时麦克风断开", ["start:live:打开微信", "release:打开微信"]) { e, _ in say(e, 1, "打开微信，找到小王"); e.lost() }
        await go("句尾说停", ["start:live:打开微信", "halt"]) { e, _ in say(e, 1, "打开微信，找到"); e.final(u(1, "打开微信，找到小王，停")) }
        await go("转述别人的话", ["ignored"], mine: { _ in false }) { e, _ in say(e, 1, "我昨天跟他说，打开那个文件，他不听"); e.final(u(1, "我昨天跟他说，打开那个文件，他不听")) }
        await go("做事时又有新任务", ["add:用户又说：打开微信"], busy: true) { e, _ in e.lull(u(1, "打开微信")); e.pause(u(1, "打开微信")); e.final(u(1, "打开微信")) }
        await go("已经打开了又接着说", ["start:draft:打开微信", "allow:guess", "add:用户说完了，最后说的是：找到小王", "release:打开微信，找到小王"]) { e, h in e.lull(u(1, "打开微信")); e.pause(u(1, "打开微信")); h.acted = true; e.resumed(1); e.final(u(1, "打开微信找到小王")) }
        // Another app has just begun recording: the words alone no longer decide.
        await go("对别的应用口述", ["ignored"], mine: { _ in false }) { e, h in h.beside = true; say(e, 1, "帮我写一封邮件，发给小王"); e.lull(u(1, "帮我写一封邮件，发给小王")); e.pause(u(1, "帮我写一封邮件，发给小王")); e.final(u(1, "帮我写一封邮件，发给小王")) }
        await go("别的应用在录，这句还是对它说的", ["start:guess:打开微信", "release:打开微信"]) { e, h in h.beside = true; e.lull(u(1, "打开微信")); e.pause(u(1, "打开微信")); try? await Task.sleep(for: .milliseconds(10)); e.final(u(1, "打开微信")) }
        await go("别的应用在录，喊了名字就不用猜", ["start:draft:Dive，打开微信", "allow:guess", "release:Dive，打开微信"], mine: { _ in false }) { e, h in h.beside = true; e.lull(u(1, "Dive，打开微信")); e.pause(u(1, "Dive，打开微信")); e.final(u(1, "Dive，打开微信")) }
        await go("别的应用在录时说的确认不算", ["not-you"], busy: true, asked: nowMs() - 2000) { e, h in h.beside = true; e.final(u(1, "确认")) }
        await go("别的应用在录时喊停照样停", ["halt"], busy: true) { e, h in h.beside = true; e.final(u(1, "停下")) }
        // Whose voice it is.
        func v(_ i: Int, _ who: Who, _ l: [(String, Bool)], _ at: Double = nowMs()) -> Utterance { Utterance(id: i, at: at, text: l.map(\.0).joined(), who: who, words: l.count > 1 ? l.map { .init(s: $0.0, mine: $0.1) } : []) }
        await go("旁人下命令", ["stranger"]) { e, _ in e.lull(v(1, .other, [("打开微信", false)])); e.pause(v(1, .other, [("打开微信", false)])); e.final(v(1, .other, [("打开微信", false)])) }
        await go("旁人说确认", ["not-you"], busy: true, asked: nowMs() - 2000) { e, _ in e.final(v(1, .other, [("确认", false)])) }
        await go("听不准的确认", ["not-you"], busy: true, asked: nowMs() - 2000) { e, _ in e.final(v(1, .unsure, [("确认", true)])) }
        await go("本人说确认", ["answer:true"], busy: true, asked: nowMs() - 2000) { e, _ in e.final(v(1, .me, [("确认", true)])) }
        await go("旁人喊停也停", ["halt"], busy: true) { e, _ in e.final(v(1, .other, [("停下", false)])) }
        await go("一句里夹着旁人的话", ["start:none:打开微信找到小王"]) { e, _ in e.final(v(1, .me, [("打开微信", true), ("晚上吃火锅吗", false), ("找到小王", true)])) }
        await go("边说边做时夹着旁人的话", ["start:live:打开微信", "add:用户说完了，最后说的是：找到小王", "release:打开微信，找到小王"]) { e, _ in e.partial(u(1, "打开微信，晚上")); e.partial(u(1, "打开微信，晚上")); e.final(v(1, .me, [("打开微信，", true), ("晚上吃火锅吗", false), ("找到小王", true)])) }
        await go("旁人开头不动手", ["stranger"]) { e, h in h.voice = .other; say(e, 1, "打开微信，找到小王"); e.final(v(1, .other, [("打开微信，找到小王", false)])) }
        await go("准备之后发现是旁人", ["start:draft:打开微信", "retreat", "stranger"]) { e, _ in e.lull(u(1, "打开微信")); e.pause(v(1, .other, [("打开微信", false)])); e.final(v(1, .other, [("打开微信", false)])) }
        // 每件事一本，翻得到，忘不掉
        do {
            func t(_ ok: Bool, _ what: String) { n += 1; if !ok { bad.append("✗ " + what) } }
            let d = FileManager.default.temporaryDirectory.appendingPathComponent("dive-matters-\(getpid())"); defer { try? FileManager.default.removeItem(at: d) }
            func disk() -> String { ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined() }
            var b = Matters(d), m = b.begin("把报名信都登记好"); t(m.id == 1 && b.books.isEmpty && !m.planned, "没做什么就不留下")
            m.steps = ["看信", "登记"]; m.ticked = [1]
            b.took("告诉她我八点到，别等我吃饭", message: true); b.took("13800001234", message: false); b.took("3", message: false)
            for i in 1...300 {
                m.rounds = i; m.notes.append(.init(text: "第\(i)封 来信人\(i) 要 \(i % 4 + 1) 个位子", round: i))
                b.add(.init(n: i, id: i == 9 ? "local.secret" : "local.desk", app: "报名台", title: "信箱", screen: "[控件]\n#1 textarea \"正文\" = \"来自 来信人\(i)，电话 13800001234，暗号 \(i * 37)\" @5,5\n#2 row \"每屏都有的一行\" @9,9", did: ["type \"告诉她我八点到，别等我吃饭\" → 已输入"]), ["type [13 字] → 已输入"], to: m)
            }
            m.stays = [.init(id: "local.secret", app: "密", title: "密", page: "", from: 9, to: 9), .init(id: "local.desk", app: "报名台", title: "信箱", page: "", from: 10, to: 300)]; b.save(m)
            t(await b.recall(1, 12, "").contains("八点到") && !disk().contains("八点到") && !disk().contains("13800001234") && disk().contains("[11 字]") && disk().contains("暗号 444"), "打的字在内存里有，硬盘上没有")
            t(m.book().count < 6500 && m.book().contains("第300封") && m.book().contains("把报名信都登记好") && m.book().contains("☐2 登记") && m.book().contains("更早的记录"), "三百条记录的本子不长，也不瞒 \(m.book().count)")
            let whole = await b.recall(1, nil, ""); t(whole.contains("第 1/") && whole.contains("第1封"), "整本能一段段看")
            // 重新开始
            b = Matters(d); t(b.books[1]?.notes.count == 300 && b.open.map(\.id) == [1] && b.begin("别的").id == 2, "重启后还在")
            let hit = await b.recall(nil, nil, "来信人77 暗号"); t(hit.split(separator: "\n").dropFirst().first?.contains("1:77（") == true, "按词翻得到那一轮 \(hit.clipped(200))"); t(await b.recall(nil, nil, "每屏都有").contains("1:1 到 1:300"), "到处都有的只说一次"); t(await b.recall(nil, nil, "报名信登记").contains("1 号的本子"), "差一两个字也翻得到"); t(await b.recall(nil, nil, "完全无关zz").contains("没翻到"), "没有就说没有")
            t(b.list(but: 2).contains("1 号") && b.list(but: 2).contains("1/2 步") && b.list(but: 1).isEmpty, "没做完的列得出来 \(b.list(but: 2))")
            t(b.proof(1, now: "").contains("[各处最后一次看到的样子]") && b.proof(1, now: "").count < 14_000, "验收拿得到原文")
            b.sweep(hidden: { $0 == "local.secret" }); t(await b.recall(1, 9, "").contains("没有存着") && !disk().contains("来信人9 ") && disk().contains("来信人10 ") && b.books[1]?.notes.count == 299, "后来不给看的应用，存过的也拿掉")
            b.sweep(Date().addingTimeInterval(8 * 86400)); t(await b.recall(1, 12, "").contains("没有存着") && b.books[1] != nil, "画面留七天"); b.sweep(Date().addingTimeInterval(31 * 86400)); t(b.books.isEmpty && disk().isEmpty, "本子留三十天")
            let old = FileManager.default.temporaryDirectory.appendingPathComponent("dive-job-\(getpid()).json"); try? Data(#"{"goal":"旧的那件","steps":["甲","乙"],"ticked":[1],"notes":["丙"],"proofs":{"丙":"丁"},"waiting":[],"at":\#(Date().timeIntervalSinceReferenceDate)}"#.utf8).write(to: old)
            b = Matters(d, before: old); t(b.open.first?.goal == "旧的那件" && b.open.first?.left == [2] && !FileManager.default.fileExists(atPath: old.path), "以前版本没做完的那件接过来")
            b.save(m); b.clear(); t(!FileManager.default.fileExists(atPath: d.path) && b.books.isEmpty, "一次全清")
        }
        // 只画在图上、控件里没有的字
        do {
            func t(_ ok: Bool, _ what: String) { n += 1; if !ok { bad.append("✗ " + what) } }
            func p(_ s: String, _ x: Double, _ y: Double, _ w: Double? = nil) -> Print.Piece { .init(text: s, box: CGRect(x: x, y: y, width: w ?? Double(s.count) * 20, height: 20)) }
            let table = [("品名", "单价", "数量"), ("灯罩", "268", "12"), ("花盆", "", "340"), ("书挡", "415", "3"), ("坐垫", "132", "57")].enumerated().flatMap { i, r in [(r.0, 40.0), (r.1, 340.0), (r.2, 700.0)].filter { !$0.0.isEmpty }.map { p($0.0, $0.1, 40 + Double(i) * 44) } }
            func say(_ l: [Print.Piece]) -> [String] { Print.lines(Print.rows(l), 1000) }
            t(say(table)[2] == "花盆 @60｜340 @730" && say(table).count == 5, "同一行放在一起，空着的格子看得出来 \(say(table))")
            for k in [0.03, -0.045] { t(Print.rows(table.map { q in var q = q; q.box.origin.y += k * q.box.midX; return q }).map { $0.map(\.text) } == Print.rows(table).map { $0.map(\.text) }, "拍歪了的先扶正 \(k)") }
            t(Print.rows([p("合计", 0, 0), p("Net", 45, 1), p("total", 110, 0), p("8,100", 600, 2)]).first?.map(\.text) == ["合计Net total", "8,100"], "一行断成几块的接起来")
            let told = Print.told([p("上半年会议纪要第三稿", 0, 0), p("上半年会议纪耍第三稿", 0, 40), p("合计 6800", 0, 80), p("合计 6300", 0, 120)], ["#1 row \"上半年会议纪要第三稿\" @5,5", "  文字 \"合计 6800\""]).map(\.told); t(told == [true, true, true, false], "控件里有的不重存，数字差一位就算没有 \(told)")
            for (l, yes) in [([p("工号", 0, 0), p("K20", 200, 0), p("密码", 0, 60)], true), ([p("Password", 0, 0), p("••••", 200, 0)], true), ([p("Forgot your password?", 0, 0)], true), ([p("请拖动滑块完成拼图", 0, 0)], true), ([p("门锁密码 4821，每周更换", 0, 0)], false), ([p("密码", 0, 0), p("每周一更换", 200, 0)], false), ([p("修改密码", 0, 0), p("退出", 0, 60)], false)] { t(Print.secret(Print.rows(l)) == yes, "画出来的密码框和验证 \(l.map(\.text)) \(yes)") }
            let long = "告诉她我八点到，别等我吃饭，钥匙在花盆底下", bubble = [p("告诉她我八点到.别等", 500, 0), p("我吃饭，钥是在花盆", 500, 26), p("底下", 500, 52), p("底下那层是谁家的", 40, 120), p("好的，订金1200", 40, 160)]
            let hid = Print.veil(Print.rows(bubble), [long, "好的"]).joined().map(\.text).joined(separator: "|"); t(!hid.contains("八点") && !hid.contains("吃饭") && !hid.contains("花盆") && hid.contains("底下那层是谁家的") && hid.contains("[2 字]，订金1200"), "发过的话在图上折了行、认错了字也只记字数 \(hid)")
            t(Print.veil([[p("合计 6800 元", 0, 0)]], ["6900", "13800001234"])[0][0].text == "合计 6800 元", "差一位的不是同一个数")
            let old = ["甲甲甲甲甲", "乙乙乙乙乙", "=丙丙丙丙", "丁丁丁丁丁"], now = ["甲甲甲甲甲", "乙乙乙乙乙", "新的一行", "=丙丙丙丙", "丁丁丁丁丁", "=1+1"]; t(Matters.unpack(Matters.pack(now, old), old) == now && Matters.pack(old, old).count == 1, "只存不一样的，读回来一字不差 \(Matters.pack(now, old))")
            let d = FileManager.default.temporaryDirectory.appendingPathComponent("dive-print-\(getpid())"); defer { try? FileManager.default.removeItem(at: d) }
            func disk() -> String { ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined() }
            let b = Matters(d), m = b.begin("看几份东西"); b.took(long, message: true); b.save(m)
            func add(_ i: Int, _ title: String, _ l: [Print.Piece], hush: Bool = false) { b.add(.init(n: i, id: "local.desk", app: "看图", title: title, screen: "[控件]\n#1 button \"关闭\" @5,5"), [], to: m, picture: Task { Print.Page(rows: Print.rows(l), width: 1000, hush: hush) }) }
            add(1, "北岸.pdf", [p("报价单", 300, 0), p("含税 9120 元", 40, 60), p("电话里先报的是 8650 元", 40, 100)]); add(2, "南坡.pdf", [p("报价单", 300, 0), p("含税 7700 元", 40, 60), p("电话里没有报价", 40, 100)]); add(3, "表", table); add(4, "登录", [p("云仓后台", 0, 0)], hush: true); add(5, "聊天", bubble)
            let a = await b.recall(nil, nil, "北岸 电话"), c = await b.recall(nil, nil, "花盆 数量"), one = await b.recall(1, 1, ""), four = await b.recall(1, 4, "")
            t(a.split(separator: "\n").dropFirst().first.map { $0.hasPrefix("1:1（") && $0.contains("8650") && $0.contains("图上的字") } == true, "名字在标题里、数在正文里，一起问也翻得到 \(a.clipped(300))"); t(c.contains("品名 @60｜单价 @360｜数量 @720") && c.contains("花盆 @60｜340 @730"), "表里的一行带着表头 \(c.clipped(300))"); t(one.contains("[图上的字]") && one.contains("8650"), "整轮打开也有"); t(!four.contains("云仓") && !disk().contains("云仓") && !disk().contains("登录"), "画面上有密码框的整轮不留")
            t(!disk().contains("八点") && !disk().contains("花盆底下") && disk().contains("订金1200"), "图上认出的也不留发过的话"); let again = Matters(d); let r = await again.recall(1, 2, ""); t(r.contains("7700") && r.contains("关闭"), "重启后读得回来 \(r.clipped(200))")
            b.add(.init(n: 6, id: "local.desk", app: "看图", title: "晚到"), [], to: m, picture: Task { try? await Task.sleep(for: .milliseconds(80)); return Print.Page(rows: [[p("迟来的字", 0, 0)]], width: 1000) }); b.clear(); try? await Task.sleep(for: .milliseconds(250)); t(disk().isEmpty, "清空以后才认完的也不留")
        }
        // The microphone is shared; only who began when is remembered.
        do {
            func t(_ ok: Bool, _ what: String) { n += 1; if !ok { bad.append("✗ " + what) } }
            let c = Company()
            c.update([7: "Chrome"], at: 1000); t(c.beside(2000, now: 3000).isEmpty && c.fact(2000, now: 3000).isEmpty, "早就在录的不影响任何一句")
            c.update([7: "Chrome", 9: "输入法"], at: 5000); t(c.beside(5200, now: 7000).map(\.name) == ["输入法"] && c.fact(5200, now: 7000) == "也在录音的应用：输入法（2 秒前开始录）", "刚开始录的记得住 \(c.fact(5200, now: 7000))")
            c.update([7: "Chrome"], at: 9000); t(c.beside(8000, now: 9500).count == 1 && c.fact(8000, now: 9500).hasSuffix("，刚停）") && c.beside(9200, now: 9900).isEmpty, "录完之后说的不受影响")
            c.update([9: "输入法"], at: 20_000); t(c.beside(20_500, now: 21_000).count == 1 && c.beside(700_000, now: 700_000).isEmpty, "录得很久的算背景")
            c.restart(); c.update([9: "输入法"], at: 30_000); t(c.beside(30_500, now: 31_000).isEmpty, "重新开麦后从头记")
            t(Company.app(in: "/System/Applications/Calculator.app/Contents/Frameworks/X.app/Contents/MacOS/X") == Company.app(in: "/System/Applications/Calculator.app/Contents/MacOS/Calculator") && Company.app(in: "/usr/bin/say") == nil, "认得出是哪个应用 \(Company.app(in: "/System/Applications/Calculator.app/Contents/MacOS/Calculator") ?? "无")")
        }
        return (n, bad)
    }
}
