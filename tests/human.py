#!/usr/bin/env python3
"""像人一样用鼠标和键盘：每个动作都发到一个真网页，由网页报告实际收到了什么。不用模型。"""
import http.server, os, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG
from ctl import call
HERE = os.path.dirname(os.path.abspath(__file__)); s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
p = subprocess.Popen([HERE + "/lab/PlayLab", "http://127.0.0.1:18080/hands.html", "return 0", "110"]); time.sleep(2.5); ok = n = 0
def go(*lines): LOG.clear(); r = call({"op": "script", "app": "PlayLab", "lines": list(lines)})["r"]; time.sleep(.35); return r, list(LOG)
def check(name, good, l, r): global ok, n; n += 1; ok += bool(good); print("✓" if good else "✗", name, "" if good else (r, l[:8]))
has = lambda l, **k: any(all(x.get(a) == b for a, b in k.items()) for x in l)
A, B = "190 250", "545 250"
r, l = go(f"click {A}"); check("单击", has(l, t="click", b=0, on="a"), l, r)
r, l = go(f"double {A}"); check("双击", has(l, t="dblclick"), l, r)
r, l = go(f"click {A} 3"); check("三击", has(l, t="click", n=3), l, r)
r, l = go(f"right {A}"); check("右键", has(l, t="contextmenu") or has(l, t="mousedown", b=2), l, r)
r, l = go(f"middle {A}"); check("中键", has(l, t="mousedown", b=1), l, r)
r, l = go(f"long {A} 700"); check("长按 700 毫秒", any(x["t"] == "mouseup" and 600 < x["ms"] < 1000 for x in l), l, r)
r, l = go(f"move {A} 200", f"move {B} 400"); check("悬停", has(l, t="enter") and has(l, t="move", on="b"), l, r)
for m in ("cmd", "shift", "opt", "cmd+shift"): r, l = go(f"click {A} with {m}"); check(f"按住 {m} 点击", has(l, t="mousedown", mod=m.replace("+", " ")), l, r)
r, l = go("scroll 500 500 down 3 with shift"); check("按住 shift 滚动", any(x["t"] == "wheel" and x["mod"] == "shift" for x in l), l, r)
r, l = go(f"drag {A} to {B}"); check("拖动", has(l, t="mousedown", on="a") and sum(x["t"] == "move" for x in l) > 4 and has(l, t="mouseup", on="b"), l, r)
r, l = go(f"down mouse {A}", f"move {B}", "up mouse"); check("按住鼠标、移动、松开", has(l, t="mousedown", on="a") and sum(x["t"] == "move" for x in l) > 4 and has(l, t="mouseup", on="b"), l, r)
r, l = go("key a"); check("按键", has(l, t="keydown", k="a") and has(l, t="keyup", k="a"), l, r)
r, l = go("hold a w 300"); check("两个键一起按", any(x["t"] == "keydown" and set(x["all"].split("+")) >= {"a", "w"} for x in l) and has(l, t="keyup", k="a"), l, r)
r, l = go("hold d 900"); check("长按一个键 900 毫秒", has(l, t="keydown", k="d") and has(l, t="keyup", k="d") and "9" in r[0].split("[")[-1][:1], l, r)
r, l = go("down w", "key space", f"click {A}", "up w"); check("按着键做别的", any(x["t"] == "keydown" and x["k"] == " " and "w" in x["all"] for x in l) and has(l, t="click") and has(l, t="keyup", k="w"), l, r)
# 反射：没有模型，只看本机自己跟不跟得上
q = None
for _ in range(20):
    q = call({"op": "observe", "app": "PlayLab"}).get("red")
    if q: break
    time.sleep(.15)
LOG.clear()
r = call({"op": "script", "app": "PlayLab", "reuse": True, "lines": [f'shape "点" {q[0]:.0f} {q[1]:.0f} 50', 'reflex "追" when see "点" do click it', "wait 3000", "reflex off"]})["r"]; k = sum(x["t"] == "dot" for x in LOG); check(f"反射：一出现就点，3 秒点中 {k} 次", k >= 5, LOG, r)
LOG.clear(); time.sleep(.8); check("删掉反射之后就停", not has(LOG, t="dot"), LOG, r)
print(f"{ok}/{n}"); p.kill()
