#!/usr/bin/env python3
"""把最近一次任务按轮列出来：每轮写了什么、花了多久、有没有带图。"""
import json, os, sys, time
rows = [json.loads(l) for l in open(os.path.expanduser("~/Library/Logs/Dive/test.jsonl"))]
i = [k for k, r in enumerate(rows) if r["k"] == "turn"][-1]; cur = []; last = rows[i]["t"]; g = []
for r in rows[i:]:
    if r["k"] in ("cmd", "quick"): cur.append((r.get("line", "quick")[:44] + ("" if r["r"].startswith(("ok", "stop", "done")) else " ✗" + r["r"][:60])))
    if r["k"] == "gen": g.append(r); print(f"{r['step']:>2} +{(r['t']-last)/1000:4.1f}s 首字{r['ttft']:>5} 首条{r['line']:>5} {'图' if r['img'] else '无图'} 控件{r['ax']:>3} | " + " / ".join(cur)); cur = []; last = r["t"]
m = lambda k: sorted(x[k] for x in g)[len(g)//2] if g else 0
print("轮数", len(g), "首字中位", m("ttft"), "带图", sum(x["img"] for x in g))
