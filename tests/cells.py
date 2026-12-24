#!/usr/bin/env python3
"""本机读格子准不准，写成代码的反射跑不跑得起来。真网页，页面自己的数据当答案。不用模型。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
from play import HERE, P, WIN
ok = n = 0
def check(name, good, r=""): global ok, n; n += 1; ok += bool(good); print("✓" if good else "✗", name, "" if good else r, flush=True)
last = lambda: json.loads(open(P).read().splitlines()[-1])["v"][0]
def page(url, js, secs):
    p = subprocess.Popen([HERE + "/lab/" + WIN, url, js, str(secs)]); time.sleep(1.5); t = time.time()
    while time.time() - t < 25:  # 等页面真的开好
        try:
            if "错误" not in str(last()): time.sleep(1); return p
        except Exception: pass
        time.sleep(.3)
    p.kill(); sys.exit("页面打不开，没测成")
def go(*l, **k): return call({"op": "script", "app": WIN, "lines": list(l), **k})["r"]
def b64(c): import base64; return base64.b64encode(c.encode()).decode()
# 关灯：25 格，网页里有每格的真颜色
p = page("https://www.logicgamesonline.com/lightsout/", "const t=[...document.querySelectorAll('td')].filter(e=>e.offsetWidth>30&&e.offsetWidth<80&&e.offsetHeight>30&&getComputedStyle(e).backgroundColor!='rgba(0, 0, 0, 0)').slice(0,25);const b=t[0].getBoundingClientRect(),z=t[24].getBoundingClientRect();return [t.map(e=>getComputedStyle(e).backgroundColor=='rgb(153, 153, 153)'?1:0).join(''),b.left/innerWidth,b.top,z.right/innerWidth,z.bottom,innerHeight]", 60)
v = last(); H = v[5]; bar = 28; box = [v[1] * 1000, (v[2] + bar) / (H + bar) * 1000, v[3] * 1000, (v[4] + bar) / (H + bar) * 1000]
grid = "grid 棋盘 5 5 " + " ".join(f"{x:.0f}" for x in box); hit = tot = 0
for k in range(5):
    r = go(grid, "js " + b64("print(cells().map(l=>l.join('')).join(''))"), **({"reuse": True} if k else {})); s = r[-1].split("代码：")[-1][:25]; want = last()[0]
    gray = {a: b for a, b in zip(s, want)}; good = sum(gray[a] == b for a, b in zip(s, want)); hit += good; tot += 25
    go(f"click 棋盘:{k % 5 + 1}:{(k * 2) % 5 + 1}", reuse=True); time.sleep(.5)
check(f"关灯读格子 {hit}/{tot}", hit == tot, (s, want, r))
code = "const c=cells();mem.n=(mem.n||0)+1;print('第'+mem.n+'次');if(mem.n<=3)act('click 棋盘:3:'+mem.n)"
a = last()[0]; r = go(grid, 'reflex "试" when every 300 do js ' + b64(code), "wait 2200", reuse=True); time.sleep(.3); m = call({"op": "meter"}); check("写成代码的反射自己在跑，记得住上次", last()[0] != a and "第" in str(m["reflexes"]), (r, m["reflexes"], a, last()[0]))
r = go('reflex "坏" when every 300 do js ' + b64("cels("), reuse=True); check("代码写错，建的时候就说", "出错" in r[-1], r)
r = go('reflex "越" when every 300 do js ' + b64("act('open \"计算器\"')"), "wait 800", reuse=True); m = call({"op": "meter"})["reflexes"]; go("reflex off", reuse=True); check("代码里也不能越权", "只能用鼠标和键盘" in m, (r, m))
p.kill(); p.wait()
print(f"{ok}/{n}")
