#!/usr/bin/env python3
"""反射有多快：3 秒里点中会跳的圆点几次、点固定按钮几次、按键几次。没有模型。用法：[LANE=N] pace.py"""
import http.server, json, os, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG
from ctl import call
HERE = os.path.dirname(os.path.abspath(__file__)); port = 18080
s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); threading.Thread(target=s.serve_forever, daemon=True).start()
p = subprocess.Popen([HERE + "/lab/PlayLab", f"http://127.0.0.1:{port}/hands.html", "return 0", "60"], stderr=subprocess.DEVNULL); time.sleep(2.5)
def go(*l, app="PlayLab"): return call({"op": "script", "app": app, "reuse": True, "lines": list(l)})["r"]
W = ["wait 100"] * 30; q = None
for _ in range(20):
    q = call({"op": "observe", "app": "PlayLab"}).get("red")
    if q: break
    time.sleep(.15)
hit = []
for _ in range(2): LOG.clear(); t = time.time(); go(f'shape "点" {q[0]:.0f} {q[1]:.0f} 50', 'reflex "追" when see "点" do click it', *W, "reflex off"); hit.append(round(sum(x["t"] == "dot" for x in LOG) / (time.time() - t) * 3, 1)); time.sleep(.3); q = call({"op": "observe", "app": "PlayLab"}).get("red") or q
key = []
for k in ("a", "space"): LOG.clear(); t = time.time(); go(f'reflex "按" when every 100 rest 0 do key {k}', *W, "reflex off"); key.append(round(sum(x["t"] == "keydown" for x in LOG) / (time.time() - t) * 3, 1)); time.sleep(.2)
p.kill()
def lab(kind):
    b = subprocess.Popen([HERE + "/lab/TurnLab", "0", "0"], stderr=subprocess.DEVNULL); time.sleep(1.2); r = lambda: [json.loads(x) for x in open("/tmp/dive-TurnLab.jsonl")]; x, y = r()[0][kind]; t = time.time()
    call({"op": "script", "app": "TurnLab", "lines": [f'reflex "点" when every 100 rest 0 do click {x:.0f} {y:.0f}', *W, "reflex off"]}); n = sum(z["ev"] == kind for z in r()); d = time.time() - t; b.kill(); b.wait(); return round(n / d * 3, 1)
print("每 3 秒：跳动的圆点", hit, "｜按 a / 空格", key, "｜真按钮", lab("button"), "｜画的按钮", lab("drawn"))
