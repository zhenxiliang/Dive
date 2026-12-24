#!/usr/bin/env python3
"""按文字找目标：在没有控件信息的画布上，点到的是不是写着那几个字的地方。不用模型。"""
import http.server, os, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG, show
from ctl import call
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
show("http://127.0.0.1:18080/garden.html?s=7&watch=1"); time.sleep(.6); ok = 0
call({"op": "observe", "app": "Safari"})
T = [('click "向日葵"', "选中向日葵"), ('click "坚果墙"', "选中坚果墙"), ('click "豌豆射手"', "选中豌豆射手"), ('click "向日葵"', "选中向日葵"), ('click "不存在的字"', None)]
for l, want in T:
    n = len(LOG); r = call({"op": "script", "app": "Safari", "lines": [l], "reuse": True})["r"][0]; time.sleep(.15)
    got = [x["ev"] for x in LOG[n:] if "ev" in x]; good = (got[:1] == [want]) if want else not got; ok += good; print("✓" if good else "✗", r[:120], "| 页面:", got)
print(f"{ok}/{len(T)}")
