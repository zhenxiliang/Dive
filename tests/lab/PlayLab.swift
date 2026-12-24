// 在自己的后台小窗口里打开任意网页游戏，不占用你的浏览器，不抢焦点，不出声。
// 用法：PlayLab 网址 读分数的JS [秒数]。每 0.5 秒把 {t, v, raf} 记到 /tmp/dive-程序名.jsonl；并排测时复制几份、各起一个名字。
import AppKit
import WebKit
let A = CommandLine.arguments, me = (A[0] as NSString).lastPathComponent, out = "/tmp/dive-\(me).jsonl"
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let busy = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "游戏测试，不能被系统降速")
let f = NSScreen.screens[0].visibleFrame, w = NSWindow(contentRect: NSRect(x: f.minX + 30, y: f.minY + 30, width: 1120, height: 780), styleMask: [.titled], backing: .buffered, defer: false)
let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.mediaTypesRequiringUserActionForPlayback = .all
// 静音；数一数动画帧，确认被挡住时也在正常跑。
c.userContentController.addUserScript(WKUserScript(source: "window.__f=0;(function k(){window.__f++;requestAnimationFrame(k)})();setInterval(()=>document.querySelectorAll('audio,video').forEach(e=>e.muted=true),500)", injectionTime: .atDocumentStart, forMainFrameOnly: false))
let v = WKWebView(frame: w.contentView!.bounds, configuration: c); v.autoresizingMask = [.width, .height]
let s = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
if v.responds(to: s) { typealias F = @convention(c) (AnyObject, Selector, Bool) -> Void; unsafeBitCast(v.method(for: s), to: F.self)(v, s, false) }
final class N: NSObject, WKNavigationDelegate, WKUIDelegate {
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { w.title = v.title?.isEmpty == false ? v.title! : "网页游戏" }
    func webView(_ v: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame: WKFrameInfo, completionHandler h: @escaping () -> Void) { h() }
}
let n = N(); v.navigationDelegate = n; v.uiDelegate = n
w.title = "网页游戏"; w.contentView = v; w.isReleasedWhenClosed = false; w.orderBack(nil)
app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w])
// 和浏览器一样，cmd+r 刷新。
NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "r" { v.reload(); return nil }; return e }
FileManager.default.createFile(atPath: out, contents: Data()); let t0 = Date()
v.load(URLRequest(url: URL(string: A[1])!))
Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
    v.evaluateJavaScript("(()=>{let r;try{r=(()=>{\(A.count > 2 ? A[2] : "return 0")})()}catch(e){r='错误 '+e}const f=window.__f;window.__f=0;return JSON.stringify([r,f])})()") { r, _ in
        guard let j = r as? String, let h = FileHandle(forWritingAtPath: out) else { return }
        h.seekToEndOfFile(); h.write(Data("{\"t\": \(Int(Date().timeIntervalSince(t0) * 1000)), \"v\": \(j)}\n".utf8)); try? h.close()
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + (A.count > 3 ? Double(A[3])! : 180)) { exit(0) }
app.run()
