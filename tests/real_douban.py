#!/usr/bin/env python3
"""真实网站自动核对：豆瓣电影 Top 250，跨页查名次。标准答案另外从网站取得，榜单会变，用之前先更新 ANS。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
ANS = {7: ("美丽人生", "9.5"), 19: ("无间道", "9.3"), 28: ("龙猫", "9.2"), 34: ("乱世佳人", "9.3"), 41: ("猫鼠游戏", "9.1"), 53: ("大闹天宫", "9.4"), 62: ("本杰明", "9.0"), 66: ("功夫", "8.9"), 77: ("沉默的羔羊", "8.9"), 88: ("密室", "8.9"), 95: ("春光乍泄", "9.0"), 103: ("幽灵公主", "8.9"), 112: ("爱在日落黄昏时", "8.9"), 120: ("入殓师", "8.8")}  # 2026-12-22
if __name__ == "__main__":
    Q = [(28, 53), (7, 41, 66), (34, 77), (19, 62, 88), (95, 103), (28, 112, 120)]; good = 0
    for q in Q:
        subprocess.run(["zsh", "tests/restart.sh"]); subprocess.run(["open", "-g", "-a", "Safari", "https://movie.douban.com/top250"]); time.sleep(3.2); at = os.path.getsize(T); t = time.time()
        call({"op": "run", "app": "Safari", "text": "豆瓣电影 Top 250 里排第 " + "、".join(map(str, q)) + " 名的分别是什么电影，评分多少"})
        while time.time() - t < 35:
            time.sleep(.2); st = call({"op": "state"})
            if not st["busy"]: break
        said = st["said"][-1] if st["said"] else st["summary"]; full = "\n".join(st["said"][-2:]) + st["summary"]
        # 每个名次后面紧跟着的必须是对的片名和分数
        def right(n):
            i = full.find(str(n)); seg = full[i:i + 90] if i >= 0 else ""; return ANS[n][0] in seg and ANS[n][1] in seg
        bad = [n for n in q if not right(n)]; good += not bad
        rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]; c = [r["line"].split()[0] for r in rows if r["k"] == "cmd"]
        print("✓" if not bad else "✗", q, f"{time.time()-t:.0f}s {sum(r['k']=='gen' for r in rows)} 轮 note {c.count('note')}", "" if not bad else ("错在", bad, said[:200].replace("\n", " / ")))
    print(f"{good}/{len(Q)}")
