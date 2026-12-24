#!/usr/bin/env python3
"""图片形状对 DeepSeek 报坐标准不准的影响。目标位置由本机从同一张图里量出，误差按 0–1000 计。aimshape.py [每种次数] [形状…]"""
import os, re, statistics as st, sys
src = open(os.path.dirname(os.path.abspath(__file__)) + "/move.py").read(); exec(src[:src.index("what = sys.argv[1]")])
W, H = 1351, 1000
SHAPE = {"原样": None, "补到高1000": (W, 1000, 1), "拉到高1000": (W, 1000, 0), "拉成1000见方": (1000, 1000, 0)}
n = int(sys.argv[1]) if len(sys.argv) > 1 else 24; R = {k: [] for k in SHAPE if len(sys.argv) < 3 or k in sys.argv[2:]}; tok = {}
page("line", 900, 20)
for i in range(n):
    for k in R:
        f = SHAPE[k]; a = {"op": "ask", "app": "MoveLab", "real": True, "text": "用户说：点一下那个红色的圆\n[目标] MoveLab「会动的目标」后台\n[截图] 目标窗口，坐标 0–1000，不是像素\n[控件]\n  文字 \"会动的目标\" @58,27"}
        if f: a["form"] = list(f)
        r = call(a); m = re.search(r"click (\d+)[ ,]+(\d+)", r.get("answer", "")); q = r.get("red")
        if not m or not q: continue
        x, y = int(m[1]), int(m[2]); y = y * 1000 / H if f and f[2] else y
        R[k].append((x - q[0], y - q[1], q[1])); tok[k] = r["in"]
P.kill()
for k, l in R.items():
    if l: d = [((a / 1000 * W) ** 2 + (b / 1000 * H) ** 2) ** .5 for a, b, _ in l]; print(f"{k}: {len(l)} 次，纵向误差中位 {st.median(abs(b) for _, b, _ in l):.0f}‰、最大 {max(abs(b) for _, b, _ in l):.0f}‰；横向中位 {st.median(abs(a) for a, _, _ in l):.0f}‰；偏离超过 20 像素的 {sum(x > 20 for x in d)}/{len(l)}；输入 {tok[k]}")
