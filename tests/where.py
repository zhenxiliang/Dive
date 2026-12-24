#!/usr/bin/env python3
"""最近一个任务的时间花在哪：模型、看屏、动手、等画面稳定。用法：where.py [倒数第几个=1]"""
import json, os, sys
rows = [json.loads(l) for l in open(os.path.expanduser("~/Library/Logs/Dive/test.jsonl"))]
st = [i for i, r in enumerate(rows) if r["k"] == "turn"]; n = int(sys.argv[1]) if len(sys.argv) > 1 else 1
rows = rows[st[-n]:(st[-n + 1] if n > 1 else None)]; t0 = p = rows[0]["t"]
print(rows[0]["goal"]); tot = {}
for r in rows[1:]:
    d = r["t"] - p; p = r["t"]; w = r["k"] + (":" + r["line"].split()[0] if r["k"] == "cmd" else ""); tot[w] = tot.get(w, 0) + d
    print(f"  +{(r['t']-t0)/1000:6.2f}s  {d:5d}ms  {w}  {str(r['line'])[:50] if r['k'] == 'cmd' else ''}")
