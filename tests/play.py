#!/usr/bin/env python3
"""没见过的真实网页游戏：不告诉它名字和规则，看它自己摸不摸得透。play.py [dev|held|游戏名…] [old=旧版app路径] [n=次数]
dev 用来调；held 留到定稿才测，不针对它们改。环境变量 LANE 选第几道：几份隐藏实例可以并排跑点击和按键的游戏，但会互相抢焦点，悬停和拖动不能并排。"""
import json, os, statistics as st, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
sys.stdout.reconfigure(errors="replace")
from ctl import call, LANE
HERE = os.path.dirname(os.path.abspath(__file__)); T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl"); WIN = LANE + "PlayLab"; P = f"/tmp/dive-{WIN}.jsonl"; open(T, "a").close()
if not os.path.exists(f"{HERE}/lab/{WIN}"): __import__("shutil").copy(HERE + "/lab/PlayLab", f"{HERE}/lab/{WIN}")
GOAL = "玩这个网页上的游戏，自己弄清规则，尽量玩好，一直玩到赢了、输了或者没法再玩为止"
G = {
 # 名字: 网址, 读进展的 JS, 秒数, 怎么看
 "2048": ("https://play2048.co/", "return '分数 '+(document.body.innerText.match(/SCORE\\s*(\\d+)/)||[])[1]+(/game over|try again/i.test(document.body.innerText)?' 已结束':'')", 90),
 "关灯": ("https://www.logicgamesonline.com/lightsout/", "return document.body.innerText.match(/Target[^\\n]*/)?.[0]+' | 亮 '+[...document.querySelectorAll('td')].filter(e=>e.offsetWidth>30&&e.offsetWidth<80&&getComputedStyle(e).backgroundColor!='rgba(0, 0, 0, 0)').map(e=>getComputedStyle(e).backgroundColor).join(';').slice(0,900)", 110),
 "井字棋": ("https://playtictactoe.org/", "return [...document.querySelectorAll('.score')].map(e=>e.innerText).join('/')+' | '+[...document.querySelectorAll('.square div')].map(e=>e.className||'-').join(',')", 75),
 "翻牌": ("https://taniarascia.github.io/memory/", "return '配对 '+document.querySelectorAll('.match').length+' 翻开 '+document.querySelectorAll('.selected').length", 110),
 "四子棋": ("https://kenrick95.github.io/c4/", "return document.body.innerText.replace(/\\s+/g,' ').slice(-160)", 120),
 "扫雷": ("https://minesweeperonline.com/#beginner", "const q=k=>document.querySelectorAll(k).length;return '翻开 '+q('.square[class*=open]')+' 插旗 '+q('.square.bombflagged')+' 踩雷 '+q('.square.bombdeath')+' 脸 '+(document.querySelector('#face')||{}).className", 120),
 "黑白棋": ("https://www.eothello.com/", "return document.body.innerText.replace(/\\s+/g,' ').slice(0,260)", 150),
 "贪吃蛇": ("https://playsnake.org/", "return document.body.innerText.replace(/\\s+/g,' ').slice(0,160)", 75),
 "像素鸟": ("https://ellisonleao.github.io/clumsy-bird/", "return typeof game!='undefined'?JSON.stringify({s:game.data.steps,on:game.data.start,best:localStorage.getItem('me.save.topSteps')||(window.me&&me.save&&me.save.topSteps)}):'载入中'", 75),
}
SETS = {"dev": ["2048", "关灯", "井字棋", "翻牌", "四子棋"], "held": ["扫雷", "黑白棋", "贪吃蛇", "像素鸟"]}
def start(app):
    r = None
    try: r = call({"op": "state"}).get("pid")
    except Exception: pass
    if r:
        subprocess.run(["kill", str(r)]); time.sleep(.6)
    subprocess.run(["open", "-n", "-g", app, "--args", "--dev", "--headless"] + ([f"--lane={LANE}"] if LANE else []))
    for _ in range(60):
        try:
            call({"op": "state"}); os.environ.get("TUNE") and call({"op": "tune", **json.loads(os.environ["TUNE"])}); return
        except Exception: time.sleep(.1)
if __name__ == "__main__":
    old = next((a[4:] for a in sys.argv[1:] if a.startswith("old=")), None); as_ = next((a[3:] for a in sys.argv[1:] if a.startswith("as=")), "旧"); n = int(next((a[2:] for a in sys.argv[1:] if a.startswith("n=")), 1)); shots = os.environ.get("SHOTS")
    names = [g for a in sys.argv[1:] for g in SETS.get(a, [a] if a in G else [])] or SETS["dev"]
    apps = ([(as_, old)] if old else []) + ([] if "onlyold" in sys.argv else [("新", os.path.join(HERE, "../build/stage/Dive.app"))])
    for g in names:
        for i in range(n):
            for tag, app in apps if i % 2 == 0 else apps[::-1]:
                url, js, secs = G[g]; start(app); p = subprocess.Popen([HERE + "/lab/" + WIN, url, js, str(secs + 40)]); time.sleep(11); at = os.path.getsize(T); t = time.time()
                call({"op": "run", "app": WIN, "text": GOAL}); time.sleep(1)
                while time.time() - t < secs and call({"op": "state"})["busy"]: time.sleep(.4)
                el = time.time() - t; m = call({"op": "meter"}); s = call({"op": "state"})
                if shots: call({"op": "observe", "app": WIN, "save": f"{shots}/p_{g}_{tag}{i}.jpg"})
                call({"op": "stop"}); L = [json.loads(x) for x in open(P).read().splitlines()]; p.kill(); p.wait()
                rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="ignore").splitlines()]; b = [r for r in rows if r["k"] == "bill"]; c = [r["line"].split()[0] for r in rows if r["k"] == "cmd" and r["line"].strip()]
                cost = sum((r["in"] * .25 if r["est"] else r["in"] - r["hit"]) * .15 + r["out"] * .6 for r in b) / 1e6 * 7.1
                act = sum(x in ("click", "key", "use", "drag", "hold", "right", "double", "down", "path", "move") for x in c) + sum(r.get("acts") or 0 for r in rows if r["k"] == "js")
                print(f"== {g} [{tag}] {el:.0f}s，{sum(r['k']=='gen' for r in rows)} 轮，动手 {act} 次，反射触发 {m.get('driven')}，{cost*100:.1f} 分\n   进展：{str(L[-1]['v'][0])[:420] if L else '没有'}\n   它说：{(s['summary'] or '')[:150]}", flush=True)
