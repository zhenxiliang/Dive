import Foundation

/// Commands so plain that no model is needed: "打开 QQ", "往下滚一点". The whole sentence has to fit; anything more goes to the model.
enum Quick {
    private static let lead = ["dive", "你现在", "现在", "麻烦你", "麻烦", "请你", "请", "帮我", "给我", "你", "那", "就", "能不能", "可以", "直接", "继续", "再"]
    private static let tail = ["谢谢", "好吗", "可以吗", "好不好", "一下", "吧", "呗", "呀", "啊", "哦", "嘛", "了"]
    private static let sites = ["youtube": "https://www.youtube.com", "油管": "https://www.youtube.com", "百度": "https://www.baidu.com", "谷歌搜索": "https://www.google.com", "google": "https://www.google.com", "知乎": "https://www.zhihu.com", "微博": "https://weibo.com", "淘宝": "https://www.taobao.com", "京东": "https://www.jd.com", "github": "https://github.com", "b站": "https://www.bilibili.com", "哔哩哔哩": "https://www.bilibili.com", "bilibili": "https://www.bilibili.com", "小红书": "https://www.xiaohongshu.com", "豆瓣": "https://www.douban.com"]

    static func strip(_ raw: String) -> String {
        var t = Talk.clean(raw).trimmingCharacters(in: CharacterSet(charactersIn: " ，。！？,.!?")), moved = true
        while moved {
            moved = false
            for l in lead where t.lowercased().hasPrefix(l) && t.count > l.count + 1 { t = String(t.dropFirst(l.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ，,")); moved = true; break }
            for l in tail where t.hasSuffix(l) && t.count > l.count + 1 { t = String(t.dropLast(l.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ，,")); moved = true; break }
        }
        return t
    }
    /// Only while something drawn is on show: elsewhere "清屏" means something else.
    static func wipes(_ raw: String) -> Bool { let l = raw.split { "，。；！,;!".contains($0) }.map { strip(String($0)) }.filter { !$0.isEmpty }; return !l.isEmpty && l.allSatisfy(wipe) }
    private static func wipe(_ s: String) -> Bool { s.folded.range(of: "^(把)?(屏幕上的|你?画的|这些|它们?|图|画|都|全部?|东西)*(清屏|擦|擦掉|擦了|擦除|擦干净|清掉|清除|去掉|收起来|(不用|别|不要|停止)(再|继续)?(画|绘制))(了|吧)?$", options: .regularExpression) != nil }
    /// "再来一点" soon after a scroll means the same again.
    static func again(_ raw: String, _ last: (dx: Int, dy: Int, at: Double)) -> [Command]? {
        guard last.at > 0, nowMs() - last.at < 20_000 else { return nil }
        let f = Talk.clean(raw).folded
        if ["再来", "再来一下", "再来一次", "继续滚", "再滚", "还要", "继续往下", "继续往上"].contains(f) { return [.scroll(nil, dx: last.dx, dy: last.dy)] }
        if ["再来一点", "再多一点", "再一点", "再一点点", "多一点"].contains(f) { return [.scroll(nil, dx: last.dx / 2, dy: last.dy / 2)] }
        if ["滚过头了", "过头了", "往回一点", "回来一点"].contains(f) { return [.scroll(nil, dx: -last.dx / 2, dy: -last.dy / 2)] }
        return nil
    }
    /// `app` is where the command would land; browser shortcuts mean nothing elsewhere.
    static func parse(_ raw: String, app: String) -> [Command]? {
        let t = strip(raw), f = t.folded
        guard t.count <= 24, !t.contains(where: { "，。；,;、".contains($0) }) else { return nil }
        func rest(_ heads: [String]) -> String? { heads.first { t.hasPrefix($0) }.map { String(t.dropFirst($0.count)).trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 } }
        if let n = rest(["打开一下", "打开", "启动"]) {
            var name = n
            for x in ["应用", "软件", "app", "App", "APP"] where name.hasSuffix(x) && name.count > x.count { name = String(name.dropLast(x.count)).trimmingCharacters(in: .whitespaces) }
            if let a = Apps.exact(name) { return [.open(a.name)] }
            return sites[name.folded].map { [.open($0)] }
        }
        if let n = rest(["切换到", "切到", "切回"]), let a = Apps.exact(n), Apps.running(a.name) != nil { return [.open(a.name)] }
        if let m = f.range(of: "^(往|向)?(下|上)(滚动|滚|滑动|滑|翻|拉)(一点|一些|一屏|一页|点|几下)?$", options: .regularExpression), !m.isEmpty {
            let far = f.contains("屏") || f.contains("页") ? 9 : f.contains("点") || f.contains("些") ? 3 : 6
            return [.scroll(nil, dx: 0, dy: (f.contains("上") ? 1 : -1) * far * 90)]
        }
        if Safety.isBrowser(app) {
            if ["返回", "后退", "返回上一页", "回到上一页", "回上一页"].contains(f) { return [.key(["cmd+["])] }
            if ["刷新", "刷新页面", "刷新网页"].contains(f) { return [.key(["cmd+r"])] }
            if ["新建标签页", "打开新标签页", "开个新标签页"].contains(f) { return [.key(["cmd+t"])] }
            if ["前进", "往前一页"].contains(f) { return [.key(["cmd+]"])] }
            if ["下一个标签页", "切到下一个标签页", "切换到下一个标签页", "下个标签页"].contains(f) { return [.key(["ctrl+tab"])] }
            if ["上一个标签页", "切到上一个标签页", "切换到上一个标签页", "上个标签页"].contains(f) { return [.key(["ctrl+shift+tab"])] }
            if ["页面放大", "放大页面", "网页放大", "放大网页", "字大"].contains(f) { return [.key(["cmd+="])] }
            if ["页面缩小", "缩小页面", "网页缩小", "缩小网页"].contains(f) { return [.key(["cmd+-"])] }
        }
        if !app.isEmpty { if f == "全选" { return [.key(["cmd+a"])] }; if ["撤销", "撤回上一步"].contains(f) { return [.key(["cmd+z"])] }; if f == "复制" { return [.key(["cmd+c"])] } }
        return nil
    }
}
