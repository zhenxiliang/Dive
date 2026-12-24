#!/usr/bin/env python3
"""它到底认不认得清这个游戏？定格随机局面，让模型报数，和真实数据对答案。"""
import http.server, json, os, re, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG, show
from ctl import call
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
PAGE = "garden.html" if "v1" in sys.argv else "garden2.html"
from see_q import Q
tot = dict(sun=0, plant=0, plantN=0, extra=0, zrow=0, z=0, zcol=0, suns=0); N = 0
for sc in [int(x) for x in sys.argv[1:] if x.isdigit()] or range(1, 9):
    LOG.clear(); show(f"http://127.0.0.1:18080/{PAGE}?scene={sc}"); time.sleep(.5)
    tr = next((l["truth"] for l in LOG if "truth" in l), None)
    a = call({"op": "ask", "app": "Safari", "text": Q})
    try: g = json.loads(re.search(r"\{.*\}", a["answer"], re.S)[0])
    except Exception: print(sc, "答不出", a); continue
    N += 1; T = {tuple(p) for p in tr["plants"]}; G = {tuple(p) for p in g["plants"]}
    tz, gz = sorted(map(tuple, tr["zombies"])), sorted(map(tuple, g["zombies"])); rows = lambda z: sorted(r for r, _ in z)
    hit = sum(1 for t in tz if any(t[0] == q[0] and abs(t[1] - q[1]) <= 1 for q in gz))
    tot["sun"] += g["sun"] == tr["sun"]; tot["plant"] += len(T & G); tot["plantN"] += len(T); tot["extra"] += len(G - T); tot["zrow"] += rows(tz) == rows(gz); tot["z"] += len(tz); tot["zcol"] += hit; tot["suns"] += g.get("suns") == tr["suns"]
    print(f"局面{sc}: 阳光 {g['sun']}/{tr['sun']}  植物 {len(T&G)}/{len(T)}" + (f" 认错 {sorted(G-T)} 漏 {sorted(T-G)}" if T != G else "") + f"  僵尸 真{tz} 报{gz}  掉落阳光 {g.get('suns')}/{tr['suns']}  {a['ms']}ms")
print(f"合计 {N} 个局面：阳光数 {tot['sun']}/{N}，植物 {tot['plant']}/{tot['plantN']}（多报 {tot['extra']}），僵尸行全对 {tot['zrow']}/{N}，僵尸位置 {tot['zcol']}/{tot['z']}，掉落阳光数 {tot['suns']}/{N}")
