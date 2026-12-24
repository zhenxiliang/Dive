#!/usr/bin/env python3
"""“先选再放”的回执是否属实：空格子、已占的格子、买不起，逐一和页面记录对照。不用模型。"""
import http.server, os, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG, show
from ctl import call
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
show("http://127.0.0.1:18080/garden.html?s=7&watch=1"); time.sleep(.5); call({"op": "observe", "app": "Safari"}); ok = n = 0
for l, want in (("grid 草地 5 9 52 238 956 978", None), ('use "向日葵" 草地:1:1', True), ('use "向日葵" 草地:1:1', False), ('use "向日葵" 草地:2:1', True), ('use "坚果墙" 草地:3:1', False)):
    k = len(LOG); r = call({"op": "script", "app": "Safari", "lines": [l], "reuse": True})["r"][0]; time.sleep(.12)
    ev = [x["ev"] for x in LOG[k:] if "ev" in x]
    if want is None: continue
    real = any(e.startswith("种下") for e in ev); said = "成功" in r; n += 1; good = said == real == want; ok += good
    print("✓" if good else "✗", l, "| 回执:", r.split("=>")[1][:44], "| 页面:", ev)
print(f"{ok}/{n}")
