#!/usr/bin/env python3
"""切换前台应用之后，后台窗口还点不点得到。每轮都先让前台换一次。不用模型。"""
import http.server, os, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG, show
from ctl import call
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
call({"op": "tune", "rut": False})  # 这里要在同一处连点，和防打转无关
show("http://127.0.0.1:18080/board.html?s=4"); ok = 0
for i in range(5):
    if i: call({"op": "script", "app": "Safari", "lines": ["front"]})  # 切到前台再把焦点还回去
    LOG.clear(); call({"op": "script", "app": "Safari", "lines": ["click 400 500"]}); t = time.time()
    while time.time() - t < 1 and not any("near" in l for l in LOG): time.sleep(.02)
    got = any("near" in l for l in LOG); ok += got; print("✓" if got else "✗", f"第 {i+1} 次切换后点击")
print(f"{ok}/5")
call({"op": "tune", "rut": True})
