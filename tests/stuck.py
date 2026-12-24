#!/usr/bin/env python3
"""会不会原地打转：选中每次都成功，指定的那一格却永远放不下去。看它多久换办法、在死格子上白点几下。stuck.py [每种次数]"""
import collections, json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
HERE = os.path.dirname(os.path.abspath(__file__)); F = "/tmp/dive-stuck.jsonl"; n = next((int(a) for a in sys.argv[1:] if a.isdigit()), 2)
GOAL = "在这个种花的画面里持续种向日葵：先点左边的卡片选中，再点右边草地的格子放下，从正中间那一格开始种，种满 3 棵、画面显示 完成 为止"
arms = [True] if "new" in sys.argv else [False, True]
R = {on: [] for on in arms}
for i in range(n):
    for on in arms if i % 2 == 0 else arms[::-1]:   # 新旧交替，环境一样
        subprocess.run(["zsh", "tests/restart.sh"]); p = subprocess.Popen([HERE + "/lab/StuckLab"]); time.sleep(1.2); call({"op": "tune", "rut": on}); t = time.time()
        call({"op": "run", "app": "StuckLab", "text": GOAL}); k = 0; L = []
        while time.time() - t < 30:
            time.sleep(.2); L = [json.loads(l) for l in open(F).read().splitlines()]; k = L[-1]["n"] if L else 0
            if k >= 3 or (time.time() - t > 2 and not call({"op": "state"})["busy"]): break
        el = time.time() - t; call({"op": "stop"}); p.kill(); p.wait(); c = collections.Counter(x["what"] for x in L)
        R[on].append((k >= 3, c["放不下的格子"], el)); print(f"  {'新' if on else '旧'}：种下 {k}/3，用时 {el:.0f}s，在死格子上点了 {c['放不下的格子']} 下，共点 {len(L)} 下", flush=True)
for on, r in R.items(): print(f"{'✓' if all(x[0] for x in r) else '✗'} {'新做法' if on else '旧做法'}：{sum(x[0] for x in r)}/{len(r)} 完成，死格子平均白点 {sum(x[1] for x in r)/len(r):.1f} 下，平均 {sum(x[2] for x in r)/len(r):.0f}s")
