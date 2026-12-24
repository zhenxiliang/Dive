// 把 garden2.html 放进自己的后台小窗口里跑，不占用你的 Safari，不抢焦点。
import AppKit
import WebKit
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let f = NSScreen.screens[0].visibleFrame, w = NSWindow(contentRect: NSRect(x: f.minX + 30, y: f.minY + 30, width: 1180, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
let v = WKWebView(frame: w.contentView!.bounds); v.autoresizingMask = [.width, .height]
w.title = "花园"; w.contentView = v; w.isReleasedWhenClosed = false; w.orderBack(nil)
app.setAccessibilityMainWindow(w); app.setAccessibilityWindows([w])
v.load(URLRequest(url: URL(string: CommandLine.arguments[1])!))
DispatchQueue.main.asyncAfter(deadline: .now() + 260) { exit(0) }
app.run()
