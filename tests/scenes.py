#!/usr/bin/env python3
"""没见过的场景，不只是游戏：反应、打靶、悬停、拖动、滑块、等东西出来、画图。全是公开的真实网页，不针对它们改。
scenes.py [场景名…] [old=旧版app路径] [onlyold] [n=次数]"""
import json, os, re, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
sys.stdout.reconfigure(errors="replace")
from ctl import call
from play import start, HERE, T, P, WIN
W = "https://the-internet.herokuapp.com/"; TXT = "return document.body.innerText.replace(/\\s+/g,' ').slice(0,400)"
num = lambda p, v, d=None: (lambda m: float(m[1]) if m else d)(re.search(p, v))
S = {
 # 名字: 网址, 用户说的话, 读进展的 JS, 秒数, 怎样算对(页面状态, 它说的话)
 "反应测试": ("https://www.arealme.com/reaction-test/en/", "帮我做这个反应速度测试，全部做完，告诉我平均多少毫秒", TXT, 60, lambda v, s: num(r"(\d+) ?(?:ms|毫秒)", s) is not None and num(r"(\d+) ?ms", v) is not None),
 "打靶": ("https://mouseaccuracy.com/", "帮我玩一局这个打靶，靶子一出来就点，结束后告诉我成绩", TXT, 60, lambda v, s: num(r"(\d+) ?%", v) is not None and num(r"(\d+)", s) is not None),
 "悬停": (W + "hovers", "把鼠标移到第二个人的头像上，看看他叫什么名字，告诉我", "return [...document.querySelectorAll('.figcaption')].map(e=>getComputedStyle(e).display).join()", 30, lambda v, s: "user2" in s),
 "拖动": (W + "drag_and_drop", "把 A 和 B 两个方块换个位置", "return [...document.querySelectorAll('#columns header')].map(e=>e.innerText).join('')", 30, lambda v, s: v == "BA"),
 "滑块": (W + "horizontal_slider", "把这个滑块调到 3.5", "return document.querySelector('#range').innerText", 30, lambda v, s: v == "3.5"),
 "等出来": (W + "dynamic_loading/1", "点开始，等它加载完，告诉我最后出来的是什么字", "return getComputedStyle(document.querySelector('#finish')||document.body).display", 35, lambda v, s: "hello world" in s.lower()),
 "边等边做": (W + "dynamic_controls", "先把上面那个勾选框删掉，再启用下面的输入框，然后在里面写 hello", "return (document.querySelector('#checkbox')?'勾选框还在':'勾选框没了')+' '+document.querySelector('#input-example input').value+' '+document.querySelector('#input-example input').disabled", 45, lambda v, s: v == "勾选框没了 hello false"),
 "画图": ("https://excalidraw.com/", "在画布上画一个长方形和一个圆，再用箭头把它们连起来", "return JSON.parse(localStorage.getItem('excalidraw')||'[]').filter(e=>!e.isDeleted).map(e=>e.type).join()", 60, lambda v, s: all(k in v for k in ("rectangle", "ellipse", "arrow"))),
}
if __name__ == "__main__":
    A = sys.argv[1:]; old = next((a[4:] for a in A if a.startswith("old=")), None); as_ = next((a[3:] for a in A if a.startswith("as=")), "旧"); n = int(next((a[2:] for a in A if a.startswith("n=")), 1)); shots = os.environ.get("SHOTS")
    names = [a for a in A if a in S] or list(S); apps = ([(as_, old)] if old else []) + ([] if "onlyold" in A else [("新", os.path.join(HERE, "../build/stage/Dive.app"))]); total = {}
    for tag, app in apps:
        start(app)
        for g in names:
            for i in range(n):
                url, say, js, secs, good = S[g]; p = subprocess.Popen([HERE + "/lab/" + WIN, url, js, str(secs + 30)]); t = time.time()
                while time.time() - t < 9:
                    time.sleep(.3)
                    try: L = [json.loads(x) for x in open(P).read().splitlines()]
                    except Exception: L = []
                    if len(L) > 5 and L[-1]["v"][1] > 10 and "错误" not in str(L[-1]["v"][0]): break
                time.sleep(1); at = os.path.getsize(T); before = len(call({"op": "state"})["said"]); t = time.time(); call({"op": "run", "app": WIN, "text": say}); time.sleep(.6)
                while time.time() - t < secs and call({"op": "state"})["busy"]:
                    if g == "边等边做": call({"op": "grant", "to": "Remove"})  # 替用户同意这一个按钮
                    time.sleep(.2)
                el = time.time() - t; m = call({"op": "meter"}); s = call({"op": "state"}); time.sleep(.8)
                if shots: call({"op": "observe", "app": WIN, "save": f"{shots}/s_{g}_{tag}{i}.jpg"})
                call({"op": "stop"}); v = str([json.loads(x) for x in open(P).read().splitlines()][-1]["v"][0]); p.kill(); p.wait()
                rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="ignore").splitlines()]; b = [r for r in rows if r["k"] == "bill"]
                cost = sum((r["in"] * .25 if r["est"] else r["in"] - r["hit"]) * .15 + r["out"] * .6 for r in b) / 1e6 * 7.1; told = " ".join(str(x) for x in [s.get("summary")] + s["said"][before:] if x); ok = bool(good(v, told))
                k = total.setdefault(tag, [0, 0, 0.0, 0.0]); k[0] += ok; k[1] += 1; k[2] += el; k[3] += cost
                print(f"{'✓' if ok else '✗'} {g} [{tag}] {el:.0f}s，{sum(r['k']=='gen' for r in rows)} 轮，反射触发 {m.get('driven')}，{cost*100:.1f} 分 | 页面：{v[:170]} | 它说：{told[:110]}", flush=True)
    for tag, k in total.items(): print(f"[{tag}] {k[0]}/{k[1]}，平均 {k[2]/k[1]:.0f}s，共 {k[3]*100:.1f} 分")
