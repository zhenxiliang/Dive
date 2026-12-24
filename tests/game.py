#!/usr/bin/env python3
"""长任务实测：在后台窗口里玩塔防，胜负由页面判定。game.py idle 是什么都不做的对照。"""
import http.server, json, os, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
idle = "idle" in sys.argv; seed = next((a for a in sys.argv[1:] if a.isdigit()), "7")
page = "garden.html" if "v1" in sys.argv else "garden2.html"  # 旧版只为对比保留
def over(): return next((l for l in LOG if "over" in l), None)
subprocess.run(["open", "-g", "-a", "Safari", f"http://127.0.0.1:18080/{page}?s={seed}&speed={12 if idle else 1}&watch=1"]); time.sleep(1.0)
print(call({"op": "script", "app": "Safari", "lines": ["place center 2", "front"]})["r"])
if idle:
    t = time.time()
    while not over() and time.time() - t < 25: time.sleep(.3)
    print("对照（不操作）:", over()); sys.exit()
at = os.path.getsize(T); r = call({"op": "run", "app": "Safari", "pure": "pure" in sys.argv, "text": "玩这个花园保卫战，一直玩到胜利或者失败为止"}); print(r, flush=True); t = time.time(); shot = 0
while time.time() - t < 270:
    time.sleep(1); st = call({"op": "state"})
    if not st["busy"]: break
el = time.time() - t; st = call({"op": "state"})
if st["busy"]: call({"op": "stop"})
with open(T) as f: f.seek(at); rows = [json.loads(l) for l in f]
g = [r for r in rows if r["k"] == "gen"]; m = next((r for r in rows if r["k"] == "mission_end"), {})
print("页面判定:", over()); print("它的说法:", st["summary"], "| 说过:", st["said"][-6:])
if g:
    miss = sum(r["in"] - r["hit"] for r in g); hit = sum(r["hit"] for r in g); out = sum(r["out"] for r in g); tt = sorted(r["total"] for r in g)
    print(f"用时 {el:.0f}s，{len(g)} 轮，每轮模型中位 {tt[len(tt)//2]}ms，最慢 {tt[-1]}ms；自动点击 {m.get('auto')} 次；费用约 ${(miss*.3+hit*.006+out*1.2)/1e6:.4f}（按高峰价）")
adv = [r for r in rows if r["k"] == "advice"]
if adv: print("参谋", len(adv), "次，中位", sorted(r["ms"] for r in adv)[len(adv)//2], "ms，例：", adv[min(1, len(adv)-1)]["s"][:300].replace("\n", " / "))
json.dump({"log": LOG, "rows": rows}, open("last_game.json", "w"), ensure_ascii=False)
print("命令:", {w: sum(1 for r in rows if r["k"] == "cmd" and r["line"].split()[0] == w) for w in sorted({r["line"].split()[0] for r in rows if r["k"] == "cmd"})})
for r in [r for r in rows if r["k"] in ("cmd", "bad", "hedge")][:26]: print("  ", r.get("line", r["k"])[:110], "⇒", str(r.get("r", ""))[:70])
