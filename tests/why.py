#!/usr/bin/env python3
"""这局输在哪：点击有没有生效、阳光有没有闲置或漏收、受威胁的行有没有人守。"""
import collections, json, sys
d = json.load(open(sys.argv[1] if len(sys.argv) > 1 else "last_game.json")); L = d["log"]
ev = [l for l in L if "ev" in l]; tr = [l for l in L if "truth" in l and "at" in l]; ov = next((l for l in L if "over" in l), None)
print("结果", ov); print("点击去向", dict(collections.Counter(e["ev"] for e in ev).most_common()))
rich = [t for t in tr if t["truth"]["sun"] >= 100]; need = 0; hole = 0
for t in tr:
    s = t["truth"]; rows = {z[0] for z in s["zombies"]}; guard = {p[1] for p in s["plants"] if p[0] == "豌豆射手"}
    if rows - guard:
        hole += .5
        if s["sun"] >= 100: need += .5
print(f"阳光≥100 的时间 {len(rich)/2:.0f}s；有僵尸却没射手的行存在 {hole:.0f}s，其中买得起却没种 {need:.0f}s")
fl = [t["truth"]["suns"] for t in tr]; print(f"场上平均闲着 {sum(fl)/max(1,len(fl)):.1f} 个阳光没收")
for t in tr[::16]:
    s = t["truth"]; c = collections.Counter(p[0] for p in s["plants"]); print(f"  {t['at']:5.0f}s 阳光{s['sun']:3d} 场上{s['suns']}个 {dict(c)} 射手行{sorted(p[1] for p in s['plants'] if p[0]=='豌豆射手')} 僵尸{s['zombies']} 已灭{s['kills']}")
