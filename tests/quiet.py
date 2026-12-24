#!/usr/bin/env python3
"""Safari 窗口在后台时，点击、画线、按键能不能送到。页面自己回报。不用模型。"""
import http.server, os, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG
from ctl import call
from hands import front, mouse
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
f = front(); subprocess.run(["open", "-g", "-a", "Safari", "http://127.0.0.1:18080/board.html?s=4"]); time.sleep(1.6); LOG.clear()
r = call({"op": "script", "app": "Safari", "lines": ["click 500 500", "path 300 400 500 600 700 400", "key a", "scroll 500 500 down 3"]})
time.sleep(.4); print(*r["r"], sep="\n"); print(LOG)
for n, k in (("点击", "near"), ("画线", "stroke"), ("按键", "key"), ("滚动", "wheel")): print("✓" if any(k in l for l in LOG) else "✗", n)
print("前台没变" if front() == f else f"前台变了 {f} → {front()}")
# 测试实例只准动指定的应用，不能换窗口、不能看整个屏幕。
r = call({"op": "run", "app": "Safari", "text": "你好"}); time.sleep(4)
for l in ('window "Freeform"', 'open "Freeform"', 'open "Finder"', "look desktop", "look desktop 2"):
    x = call({"op": "script", "app": "Safari", "lines": [l]})["r"][0]; print("✓" if "只能使用现在这个应用" in x else "✗", "不许离开测试窗口:", l)
