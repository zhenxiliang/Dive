#!/usr/bin/env python3
"""塔防类的长任务还能不能玩好。模拟花园在自己的后台窗口里跑，胜负由页面判定。plan.py [old=旧版app路径] [次数] [种子]"""
import http.server, json, os, statistics as st, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG
from ctl import call
from play import start
HERE = os.path.dirname(os.path.abspath(__file__)); T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
nums = [int(a) for a in sys.argv[1:] if a.isdigit()]; n = nums[0] if nums else 1; seed = nums[1] if len(nums) > 1 else 7
old = next((a[4:] for a in sys.argv[1:] if a.startswith("old=")), None); APP = {"旧": old, "新": HERE + "/../build/stage/Dive.app"}; arms = (["旧"] if old else []) + ["新"]; R = {a: [] for a in arms}; COST = {"向日葵": 50, "豌豆射手": 100, "坚果墙": 50}
for i in range(n):
    for a in arms if i % 2 == 0 else arms[::-1]:
        start(APP[a]); LOG.clear(); p = subprocess.Popen([HERE + "/lab/GardenLab", f"http://127.0.0.1:18080/garden2.html?s={seed + i}&watch=1"]); time.sleep(2)
        at = os.path.getsize(T); t = time.time()
        call({"op": "run", "app": "GardenLab", "text": "玩这个花园保卫战，一直玩到胜利或者失败为止"})
        over = None
        while time.time() - t < 212 and not over: time.sleep(.5); over = next((l for l in LOG if "over" in l), None)
        m = call({"op": "meter"}); call({"op": "stop"}); p.kill(); p.wait(); rows = [json.loads(l) for l in open(T, "rb").read()[at:].decode(errors="ignore").splitlines()]
        b = [r for r in rows if r["k"] == "bill"]; ev = [l for l in LOG if "ev" in l]; put = [e for e in ev if e["ev"].startswith("种下")]; sun = [e for e in ev if e["ev"] == "收阳光"]
        cost = sum((r["in"] * (.25 if r["est"] else 1) - (0 if r["est"] else r["hit"])) * .15 + r["out"] * .6 for r in b) / 1e6 * 7.1
        alive = over["t"] if over else round(time.time() - t); R[a].append((over["over"] if over else "没打完", alive, len(put), len(sun), len(b), cost, over["kills"] if over else -1, sum(1 for e in ev if "失败" in e["ev"])))
        x = R[a][-1]; print(f"  {a} 种子{seed+i}：{x[0]}，撑了 {x[1]}s，消灭 {x[6]}，种下 {x[2]} 棵（前 60 秒 {sum(1 for e in put if e['at'] < 60)}），收阳光 {x[3]}，选卡失败 {x[7]}，请求 {x[4]} 次，{x[5]*100:.1f} 分，反射触发 {m.get('driven')} 次", flush=True)
for a, r in R.items(): print(f"== {a}：赢 {sum(x[0] == '胜利' for x in r)}/{len(r)}，平均撑 {st.mean(x[1] for x in r):.0f}s，消灭 {st.mean(x[6] for x in r):.1f}，种下 {st.mean(x[2] for x in r):.1f} 棵，请求 {st.mean(x[4] for x in r):.0f} 次，{st.mean(x[5] for x in r)*100:.1f} 分")
