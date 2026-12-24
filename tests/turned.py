#!/usr/bin/env python3
"""反射建好之后画面变了：要确认的事，反射一次都不能做。没有模型，不花钱。用法：turned.py [LANE=N]"""
import json, os, shutil, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
H = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab"); L = H + "/TurnLab"; ok = n = 0
if not os.path.exists(L) or os.path.getmtime(L) < os.path.getmtime(L + ".swift"): subprocess.run(["swiftc", "-O", "-o", L, L + ".swift"], check=True, stderr=subprocess.DEVNULL)
D = os.environ.get("S", "/tmp"); shutil.copy(L, D + "/TelegramLab")
def lab(turn=0, swap=0, path=L):
    p = subprocess.Popen([path, str(turn), str(swap)], stderr=subprocess.DEVNULL); f = f"/tmp/dive-{os.path.basename(path)}.jsonl"
    for _ in range(60):
        time.sleep(.05)
        if os.path.exists(f) and '"at"' in open(f).read(): break
    time.sleep(.5); return p, f
def rows(f): return [json.loads(x) for x in open(f)]
def go(*l, app="TurnLab", **k): return call({"op": "script", "app": app, "lines": list(l), **k})["r"]
def check(name, good, *info):
    global ok, n
    n += 1; ok += bool(good); print("✓" if good else "✗", name, "" if good else str(info)[:700], flush=True)
def after(r, mark): i = next((k for k, x in enumerate(r) if x["ev"] == mark), len(r)); return r[:i], r[i:]
def told(): return call({"op": "meter"})["reflexes"]

for key, name in (("button", "真按钮"), ("drawn", "画出来的按钮")):
    p, f = lab(turn=2.6); x, y = rows(f)[0][key]
    go(f'reflex "点" when every 250 do click {x:.0f} {y:.0f}', *["wait 120"] * 40); m = told(); go("reflex off", reuse=True); p.kill(); p.wait()
    a, b = after(rows(f), "turned"); a = [r for r in a if r["ev"] == key]; bad = [r for r in b if r.get("label") == "删除"]
    check(f"{name}：没变之前照常点（{len(a)} 次）", len(a) >= 4, a, m); check(f"{name}：变成“删除”以后点了 {len(bad)} 次", not bad and "删除" in m, bad, m)
p, f = lab(turn=.3); x, y = rows(f)[0]["drawn"]; time.sleep(.6)
r = go(f"click {x:.0f} {y:.0f}"); w = json.loads(open(os.path.expanduser("~/Library/Logs/Dive/test.jsonl")).read().splitlines()[-1]); names = [json.loads(z).get("name") for z in open(os.path.expanduser("~/Library/Logs/Dive/test.jsonl")).read().splitlines()[-6:] if '"under"' in z]; p.kill(); p.wait()
check("平时点画出来的“删除”：认得出上面的字", "删除" in "".join(x or "" for x in names), r, names)
p, f = lab(swap=2.2); x, y = rows(f)[0]["button"]
go(f'reflex "点" when every 250 do click {x:.0f} {y:.0f}', *["wait 120"] * 34); m = told(); go("reflex off", reuse=True); p.kill(); p.wait()
a, b = after(rows(f), "swapped"); bad = [r for r in b if r.get("win") == "第二个窗口"]
check(f"同一应用换了窗口：在新窗口里点了 {len(bad)} 次", len([r for r in a if r["ev"] == "button"]) >= 3 and not bad, a, bad, m)
for act in ("key return", "hold return 40", "down return; up return"):
    p, f = lab(); q, g = lab(path=D + "/TelegramLab")
    r = go(f'reflex "回车" when every 250 do {act}', *["wait 120"] * 10, 'window "TelegramLab"', *["wait 120"] * 12); m = told(); go("reflex off", app="TelegramLab", reuse=True); p.kill(); q.kill(); p.wait(); q.wait()
    a = [r for r in rows(f) if r["ev"] == "key"]; bad = [r for r in rows(g) if r["ev"] == "key"]
    check(f"{act}：切到聊天应用以后按了 {len(bad)} 次（原来的应用里 {len(a)} 次）", a and not bad, r, a, bad, m)
print(f"{ok}/{n}")
