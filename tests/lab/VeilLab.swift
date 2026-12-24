// 同一个窗口里叠着两个网页：一个登录页（带密码框），一个普通页。看 Dive 分不分得清哪个真的露在外面。
// 用法：VeilLab back|front|both [秒数]，说的是登录页在后面还是前面。不联网，不抢焦点。
import AppKit
import WebKit
let A = CommandLine.arguments, app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let f = NSScreen.screens[0].visibleFrame, w = NSWindow(contentRect: NSRect(x: f.minX + 30, y: f.minY + 30, width: 900, height: 620), styleMask: [.titled], backing: .buffered, defer: false)
func page(_ h: String) -> WKWebView {
    let v = WKWebView(frame: w.contentView!.bounds); v.autoresizingMask = [.width, .height]
    v.loadHTMLString("<meta charset=utf-8><style>body{font:22px system-ui;padding:40px;background:#fff}input,button{font-size:20px;margin:10px;padding:8px}</style>" + h, baseURL: nil); return v
}
let login = page("<h1>账号登录</h1><p>短信登录　扫码登录</p><p>忘记密码了</p><p>还没有账号</p><p>用户协议</p><input placeholder=手机号><br><input type=password placeholder=密码><br><button>登录</button>")
let plain = page("<h1>项目列表</h1><p>最近打开过三个项目</p><button>新建项目</button><button>导入</button><p>共享空间　回收站</p><p>团队成员</p><ul><li>甲项目<li>乙项目<li>丙项目</ul>")
let front = A.count > 1 && A[1] == "front"
// both：两个网页都藏着，外面盖着原生文字。
let both = A.count > 1 && A[1] == "both"
for v in front ? [plain, login] : [login, plain] { w.contentView!.addSubview(v) }
if both {
    let c = NSView(frame: w.contentView!.bounds); c.wantsLayer = true; c.layer?.backgroundColor = NSColor.white.cgColor; c.autoresizingMask = [.width, .height]
    for (i, x) in ["今日安排", "上午整理资料", "中午和同事吃饭", "下午修改报告", "晚上去跑步", "明天出门买菜", "周末看电影", "记得给花浇水"].enumerated() { let t = NSTextField(labelWithString: x); t.font = .systemFont(ofSize: 22); t.frame = NSRect(x: 40, y: 540 - i * 60, width: 400, height: 34); c.addSubview(t) }
    w.contentView!.addSubview(c)
}
w.title = "叠层实验"; w.isReleasedWhenClosed = false; w.orderBack(nil)
app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w])
DispatchQueue.main.asyncAfter(deadline: .now() + (A.count > 2 ? Double(A[2])! : 40)) { exit(0) }
app.run()
