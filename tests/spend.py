#!/usr/bin/env python3
"""对照实验：同样的真实任务，不同的发送方式交替跑，比较对错、用时、请求数、新内容量和花费（按平时价，免得高峰价干扰）。
用法：spend.py 旧 新 [次数]，方式见 ARMS。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
from real_douban import ANS
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
ARMS = {"旧": dict(tight=False, spots=True, once=False, keep=5), "一行": dict(tight=True, spots=True, once=True, keep=5),
        "去坐标": dict(tight=True, spots=False, once=True, keep=5), "多留": dict(tight=True, spots=True, once=True, keep=9)}
D = "https://movie.douban.com/top250"
def ranks(q): return D, "豆瓣电影 Top 250 里排第 " + "、".join(map(str, q)) + " 名的分别是什么电影，评分多少", lambda s: all(ANS[n][0] in s and ANS[n][1] in s for n in q)
TASKS = {"豆瓣跨页": ranks((19, 62, 88)), "豆瓣两页": ranks((28, 53)),
         "B站排序": ("https://www.bilibili.com", "在 B站搜索 基础模型，按最多播放排序，告诉我前 3 个视频的标题、UP主和播放量，不要打开视频", lambda s: "WorkBuddy" in s and s.count("梨子格格") >= 2 and "538" in s and "524" in s),
         "小红书搜索": ("https://www.xiaohongshu.com/explore", "在小红书搜 静音机械键盘，列出前 3 篇的标题和点赞数，不要点进去", lambda s: s.count("赞") >= 3 or s.count("键盘") >= 2),
         "闲鱼筛选": ("https://www.goofish.com", "在闲鱼搜 27寸 4K 显示器，价格 300 到 800，只看个人闲置，列出前 5 个的标题和价格，不要点进商品", lambda s: s.count("¥") + s.count("￥") >= 5)}
if __name__ == "__main__":
    arms = [a for a in sys.argv[1:] if a in ARMS] or ["旧", "一行"]; n = next((int(a) for a in sys.argv[1:] if a.isdigit()), 1); S = {a: [] for a in arms}
    for i in range(n):
        for k, (url, goal, ok) in TASKS.items():
            for a in arms if i % 2 == 0 else arms[::-1]:
                subprocess.run(["zsh", "tests/restart.sh"]); call({"op": "tune", **ARMS[a]}); subprocess.run(["open", "-g", "-a", "Safari", url]); time.sleep(3); at = os.path.getsize(T); t = time.time()
                call({"op": "run", "app": "Safari", "text": goal})
                while time.time() - t < 40:
                    time.sleep(.1); st = call({"op": "state"})
                    if st["confirm"]: call({"op": "deny"})
                    if not st["busy"]: break
                el = time.time() - t; b = [r for r in map(json.loads, open(T, "rb").read()[at:].decode().splitlines()) if r["k"] == "bill"]
                new = sum(r["in"] * .25 if r["est"] else r["in"] - r["hit"] for r in b); hit = sum(r["in"] * .75 if r["est"] else r["hit"] for r in b); out = sum(r["out"] for r in b)
                good = ok("\n".join(st["said"]) + st["summary"]); S[a].append((good, el, len(b), new, (new * .15 + hit * .003 + out * .6) / 1e6 * 7.1))
                print(f"{'✓' if good else '✗'} {k} [{a}] {el:.1f}s {len(b)} 次 新内容 {new:.0f} {S[a][-1][4]*100:.2f} 分", "" if good else (st["said"][-1:] or st["summary"]), flush=True)
    for a, r in S.items():
        m = len(r); print(f"== {a}: 对 {sum(x[0] for x in r)}/{m}，平均 {sum(x[1] for x in r)/m:.1f}s，{sum(x[2] for x in r)/m:.1f} 次请求，新内容 {sum(x[3] for x in r)/m:.0f}，{sum(x[4] for x in r)/m*100:.2f} 分钱/任务")
