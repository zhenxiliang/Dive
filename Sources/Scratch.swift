import Foundation
import WebKit

/// Paper and pencil for the model: a few lines of JavaScript, worked out on this Mac in a process of its own.
/// Nothing but arithmetic and text in there: no network, no files, no page, no way to touch the screen. What it wants done it can only ask for,
/// with act("click 300 400"), and each such request goes through the same gate as if the model had written it itself.
@MainActor final class Scratch: NSObject, WKNavigationDelegate {
    static let shared = Scratch()
    struct Result { var ok = false, text = "", acts: [String] = [], mem: String? = nil }
    /// Functions written so far. They stay until the task ends, or until something runs too long and all is let go.
    private(set) var made = ""
    func forget() { drop() }
    private var page: WKWebView?, ready = false, waiting: [CheckedContinuation<Void, Never>] = []
    private static let empty = "<!DOCTYPE html><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-eval' 'unsafe-inline'\"><script>for(const k of['fetch','XMLHttpRequest','WebSocket','EventSource','Worker','SharedWorker','RTCPeerConnection','webkitRTCPeerConnection','open','Image','indexedDB','caches'])try{Object.defineProperty(window,k,{value:undefined,writable:false,configurable:false})}catch(e){}</script>"
    private func warm() async -> WKWebView {
        if let page, ready { return page }
        if page == nil {
            let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
            let v = WKWebView(frame: .init(x: 0, y: 0, width: 10, height: 10), configuration: c); v.navigationDelegate = self; page = v; ready = false
            v.loadHTMLString(Self.empty, baseURL: nil)
        }
        if !ready { await withCheckedContinuation { waiting.append($0) } }
        return page!
    }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { if v === page { ready = true; waiting.forEach { $0.resume() }; waiting = [] } }
    /// It is loaded once with nothing in it, and never goes anywhere.
    func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler d: @escaping @MainActor (WKNavigationActionPolicy) -> Void) { d(!ready && a.request.url?.absoluteString == "about:blank" ? .allow : .cancel) }
    private func drop() { page?.navigationDelegate = nil; page = nil; ready = false; made = "" }

    func run(_ code: String, world: [String: Any] = [:], seconds: Double = 6) async -> Result {
        guard code.count < 30_000, let j = try? JSONSerialization.data(withJSONObject: [code]), let lit = String(data: j, encoding: .utf8) else { return Result(text: "这段代码不能算") }
        let seen = (try? JSONSerialization.data(withJSONObject: world)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let v = await warm()
        let wrap = "(()=>{if(!window.__b)window.__b=new Set([...Object.getOwnPropertyNames(window),'__b','print','act','cells','see','words','notes','mem']);const F=()=>{try{return Object.getOwnPropertyNames(window).filter(k=>!window.__b.has(k)&&typeof window[k]=='function').slice(0,20).map(k=>k+(String(window[k]).match(/\\(([^)]*)\\)/)||['','()'])[0].slice(0,60)).join('、')}catch(e){return ''}};const O=[],A=[],S=x=>typeof x=='string'?x:x===undefined?'undefined':JSON.stringify(x);let print=(...a)=>{if(O.length<60)O.push(a.map(S).join(' '))},act=(...a)=>{if(A.length<80)A.push(a.join(' '))};const W=\(seen);window.print=print;window.act=act;window.cells=n=>{const k=Object.keys(W.cells||{}),t=(W.cells||{})[n===undefined?k[0]:n];if(!t)throw '没有叫「'+n+'」的格子，现在有：'+k.join('、');return t};window.see=n=>(W.see||{})[n]||[];window.words=W.words||[];window.notes=W.notes||[];try{window.mem=JSON.parse(W.mem||'{}')}catch(e){window.mem={}};const M=()=>{try{const m=JSON.stringify(window.mem);return m.length<20000?m:'{}'}catch(e){return '{}'}};window.console={log:print,error:print,warn:print};try{const r=(0,eval)(\(lit)[0]);if(r!==undefined&&r!==null&&!O.length&&!A.length)O.push(S(r));return JSON.stringify([1,O.join('\\n').slice(0,2000),A,M(),F()])}catch(e){return JSON.stringify([0,String(e).slice(0,200),[],M(),F()])}})()"
        final class Once { var c: CheckedContinuation<Result, Never>?; func give(_ r: Result) { c?.resume(returning: r); c = nil } }
        let once = Once()
        return await withCheckedContinuation { k in
            once.c = k
            v.evaluateJavaScript(wrap) { [weak self] r, e in
                guard let s = r as? String, let a = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [Any], a.count == 5 else { once.give(Result(text: "没算成\(e.map { "：\($0.localizedDescription.clipped(80))" } ?? "")")); return }
                if let self, v === self.page { self.made = a[4] as? String ?? "" }
                let good = (a[0] as? Int) == 1, t = (a[1] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), acts = a[2] as? [String] ?? []
                once.give(Result(ok: good, text: good ? (t.isEmpty && acts.isEmpty ? "算完了，但没有输出：用 print 写出结果，或用 act 下指令" : t.clipped(900)) : "代码出错：\(t)", acts: acts, mem: a[3] as? String))
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                // Still going: the whole process is let go, loop and all.
                if once.c != nil { self?.drop(); once.give(Result(text: "算了 \(Int(seconds.rounded(.up))) 秒还没完，停了，之前定义的函数也清掉了")) }
            }
        }
    }
}
