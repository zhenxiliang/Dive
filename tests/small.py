#!/usr/bin/env python3
"""图片缩小后还准不准：同一批画面，分别用不同大小的图认局面、报坐标，和真实数据对。"""
import http.server, json, os, re, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG, show
from ctl import call
import see_q
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
PX = [("原大小165万", 9e9), ("120万", 1.2e6), ("80万", 8e5), ("60万", 6e5)]; T = {k: dict(p=0, pn=0, z=0, zn=0, sun=0, n=0, hit=0, tn=0, err=[]) for k, _ in PX}
for sc in ((11, 12, 13, 14) if len(sys.argv) < 2 else ()):
    LOG.clear(); show(f"http://127.0.0.1:18080/garden2.html?scene={sc}"); time.sleep(.5); tr = next(l["truth"] for l in LOG if "truth" in l)
    for k, px in PX:
        a = call({"op": "ask", "app": "Safari", "text": see_q.Q, "px": px})["answer"]; g = json.loads(re.search(r"\{.*\}", a, re.S)[0]); t = T[k]
        P = {tuple(x) for x in tr["plants"]}; t["p"] += len(P & {tuple(x) for x in g["plants"]}); t["pn"] += len(P); t["zn"] += len(tr["zombies"]); t["n"] += 1; t["sun"] += g["sun"] == tr["sun"]
        t["z"] += sum(any(z[0] == q[0] and abs(z[1] - q[1]) <= 1 for q in g["zombies"]) for z in tr["zombies"])
for seed in ([int(x) for x in sys.argv[1:]] or (5, 9, 14)):
    LOG.clear(); show(f"http://127.0.0.1:18080/board.html?s={seed}&z=24"); time.sleep(.5); r = next(l for l in LOG if "at" in l)
    c = call({"op": "observe", "app": "Safari"})["crop"]; W, Hh = [float(x) for x in re.findall(r"-?[\d.]+", c)[2:4]]; top = Hh - r["h"]
    q = "依次给出这些图形中心的坐标，每行只写两个数：x y，0 到 1000 的归一化值，相对整张截图：" + "、".join(r["ready"])
    for k, px in PX:
        v = [[float(x) for x in re.findall(r"[\d.]+", l)[-2:]] for l in call({"op": "ask", "app": "Safari", "text": q, "px": px})["answer"].splitlines() if len(re.findall(r"[\d.]+", l)) >= 2]
        for (x, y), g in zip(r["at"], v):
            e = ((g[0] / 1000 * W - x) ** 2 + (g[1] / 1000 * Hh - top - y) ** 2) ** .5; T[k]["err"].append(e); T[k]["hit"] += e <= 14; T[k]["tn"] += 1
for k, t in T.items(): e = sorted(t["err"]); print(f"{k}\t植物 {t['p']}/{t['pn']}  僵尸 {t['z']}/{t['zn']}  阳光 {t['sun']}/{t['n']}  24像素目标点中 {t['hit']}/{t['tn']}，误差中位 {e[len(e)//2]:.1f} 最大 {e[-1]:.1f} 像素")
