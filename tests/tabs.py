#!/usr/bin/env python3
"""已经开着的网页，是直接过去，还是又开一个新的。真实网站，只看不动。从计算器出发，浏览器在旁边开着。用法：[LANE=N] tabs.py [场景…]"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl")
D, B, G, S = "https://movie.douban.com/top250", "https://www.bilibili.com/v/popular/rank/all", "https://github.com/ggml-org/llama.cpp", "https://www.smzdm.com"
# 名字: (依次打开的网页，最后一个在眼前；要求；该不该新开)
C = {"豆瓣": ([D, S], "豆瓣 Top 250 排第三的是什么电影", False),
     "B站榜": ([B, D], "B站排行榜现在第一名是哪个视频", False),
     "GitHub": ([G, B], "看看 llama.cpp 那个 GitHub 页面有多少 star", False),
     "没开着的": ([S], "少数派网站首页最新一篇文章的标题是什么", True)}
subprocess.run(["open", "-g", "-a", "Calculator"]); n = good = 0
for k in [a for a in sys.argv[1:] if a in C] or C:
    urls, goal, new = C[k]
    for u in urls: subprocess.run(["open", "-g", "-a", "Safari", u]); time.sleep(1.6)
    time.sleep(1.5); at = os.path.getsize(T); said = len(call({"op": "state"})["said"]); t = time.time()
    call({"op": "run", "app": "计算器", "besides": ["Safari"], "text": goal})
    while time.time() - t < 40:
        time.sleep(.15); st = call({"op": "state"})
        if st["confirm"]: call({"op": "deny"})
        if not st["busy"]: break
    else: call({"op": "stop"})
    rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]; c = [r["line"] for r in rows if r["k"] == "cmd"]
    opened = sum(l.startswith("open ") and ("http" in l or "." in l) or l.startswith("key cmd+t") for l in c); ok = (opened > 0) == new; good += ok
    b = [r for r in rows if r["k"] == "bill"]; n += len(b)
    print("✓" if ok else "✗", k, f"{time.time() - t:.0f}s 新开 {opened} 次 |", " / ".join(c)[:260], "|", " ".join(st["said"][said:])[:110] or st["summary"], flush=True)
m = call({"op": "meter"}); print(f"{good} 条符合；请求 {n} 次；本实例今天累计 {m['yuan']:.4f} 元")
