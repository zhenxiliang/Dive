// 自己的小浏览器：打开真实网站，窗口压在最下面，不可见时也照样刷新，不用动主人的 Safari。
// 用法：WebLab 网址 [活多少秒]。从标准输入读命令：go 网址 / press 正则（扮主人点一下写着这些字的链接或按钮，优先点看得见的）/ type 文字（往当前输入框打字）/ js 代码（算出一个值）/ rule 代码（以后每次页面载入完都先跑它，写 off 取消；用来扮网站自己的变化）。每条回一行。
import AppKit
import WebKit
let A = CommandLine.arguments, app = NSApplication.shared; app.setActivationPolicy(.prohibited)
final class V: WKWebView {
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    // 没有菜单栏，刷新的快捷键自己认。
    override func keyDown(with e: NSEvent) { if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "r" { reload(); return }; super.keyDown(with: e) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "r" { reload(); return true }; return super.performKeyEquivalent(with: e) }
}
var rule = ""
final class D: NSObject, WKNavigationDelegate, WKUIDelegate {
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { w.title = v.title ?? ""; if !rule.isEmpty { v.evaluateJavaScript(rule) } }
    // 新窗口也在这一个里打开。
    func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? { v.load(a.request); return nil }
    // 不下载任何东西。
    func webView(_ v: WKWebView, decidePolicyFor r: WKNavigationResponse) async -> WKNavigationResponsePolicy { r.canShowMIMEType ? .allow : .cancel }
}
let d = D(), s = NSScreen.screens[0].visibleFrame, w = NSWindow(contentRect: NSRect(x: s.minX + 30, y: s.minY + 20, width: 1280, height: 840), styleMask: [.titled], backing: .buffered, defer: false)
let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
let v = V(frame: w.contentView!.bounds, configuration: c); v.autoresizingMask = [.width, .height]; v.navigationDelegate = d; v.uiDelegate = d
v.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
if v.responds(to: Selector(("_setWindowOcclusionDetectionEnabled:"))) { v.setValue(false, forKey: "windowOcclusionDetectionEnabled") }
w.contentView!.addSubview(v); w.isReleasedWhenClosed = false; w.title = "网页"
w.orderBack(nil); app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w]); w.makeFirstResponder(v)
v.load(URLRequest(url: URL(string: A[1])!))
let press = """
(function(p){const r=new RegExp(p,'i'),t=e=>((e.innerText||'')+' '+(e.getAttribute('aria-label')||'')+' '+(e.title||'')).trim();
const l=[...document.querySelectorAll('a,button,summary,label,input[type=button],input[type=submit],[role=button],[role=menuitem],[role=option],[role=combobox]')].filter(e=>r.test(t(e)));
const seen=l.filter(e=>{const b=e.getBoundingClientRect();return b.width>2&&b.height>2&&b.bottom>0&&b.top<innerHeight&&b.right>0&&b.left<innerWidth});
const e=seen[0]||l[0]; if(!e) return '没有'; e.click(); return '点了「'+t(e).slice(0,30)+'」'+(seen.length?'':'（在画面外）')})
"""
func say(_ x: String) { print(x.replacingOccurrences(of: "\n", with: " ")); fflush(stdout) }
Thread.detachNewThread { while let l = readLine() { DispatchQueue.main.async {
    let p = l.split(separator: " ", maxSplits: 1).map(String.init); guard p.count == 2, let j = try? JSONSerialization.data(withJSONObject: [p[1]]), let q = String(data: j, encoding: .utf8) else { say("?"); return }
    switch p[0] {
    case "go": v.load(URLRequest(url: URL(string: p[1])!)); say("去了")
    case "press": v.evaluateJavaScript(press + "(...\(q))") { r, e in say(r as? String ?? "\(e.map { $0.localizedDescription } ?? "?")") }
    case "type": v.evaluateJavaScript("(function(x){const e=document.activeElement; if(!e||!('value' in e)) return '没有输入框'; e.value=x; e.dispatchEvent(new Event('input',{bubbles:true})); return '打了字'})(...\(q))") { r, _ in say(r as? String ?? "?") }
    case "js": v.evaluateJavaScript(p[1]) { r, e in say(r.map { "\($0)" } ?? "\(e.map { $0.localizedDescription } ?? "空")") }
    case "rule": rule = p[1] == "off" ? "" : p[1]; say("好")
    default: say("?") }
} } ; DispatchQueue.main.async { exit(0) } }
DispatchQueue.main.asyncAfter(deadline: .now() + (Double(A.dropFirst(2).first ?? "") ?? 600)) { exit(0) }
app.run()
