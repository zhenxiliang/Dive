#!/usr/bin/env python3
"""按眼睛标注准不准：在维基百科的鹈鹕照片上圈嘴、圈翅膀、圈照片外的段落，量圈的中心离正确位置多远。
画完再让模型核对一眼试过：没有更准（14/15 对 15/15），每件多 1 秒、贵一倍，所以没有用。
用法：aimink.py [遍数]"""
import os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
from long import say, osa
N = int(sys.argv[1]) if len(sys.argv) > 1 else 4
# 正确位置：离照片下面“大白鵜鶘”那个链接横竖各多少个点（版面每次不一样，照片和它说明的相对位置不变）；最后一个数是允许差多少个点
Q = [("在照片里把鹈鹕的嘴圈出来", -64, -108, 35), ("在照片里把鹈鹕扬起来的翅膀圈出来", 60, -164, 50), ("用箭头指一下照片里鹈鹕的眼睛", -33, -134, 25)]
old = set(osa("get id of every window").split(", ")); subprocess.run(["open", "-g", "-a", "Safari", "https://zh.wikipedia.org/wiki/鹈鹕"])
for _ in range(40):
    time.sleep(.2); new = [w for w in osa("get id of every window").split(", ") if w and w not in old]
    if new: break
time.sleep(4); call({"op": "pin", "app": "Safari"})
try:
    import re
    def link():
        """页面会自己插横幅、换版面，每次都重新找参考点。"""
        o = call({"op": "observe", "app": "Safari"}); c = [float(x) for x in re.findall(r"-?[\d.]+", o["crop"])]
        m = re.search(r'link "大白[鵜鹈][鶘鹕]".*?@(\d+),(\d+)', o["text"]) or sys.exit("没找到照片说明"); return c[0] + int(m[1]) / 1000 * c[2], c[1] + int(m[2]) / 1000 * c[3]
    for check in (False,):
        m0 = call({"op": "meter"}); ok = 0; sec = []; row = []
        for i in range(N):
            for q, fx, fy, tol in Q:
                call({"op": "stop"}); r = say(q, 25); L = link(); sec.append(r["sec"]); best = None
                for p in call({"op": "ink"})["places"]:
                    if p["text"]: continue
                    # 箭头看离得最近的那一头，圈看中心
                    r = p["at"]; X, Y = L[0] + fx, L[1] + fy
                    pts = [(r[0], r[1]), (r[0] + r[2], r[1]), (r[0], r[1] + r[3]), (r[0] + r[2], r[1] + r[3])] if "箭头" in q else [(r[0] + r[2] / 2, r[1] + r[3] / 2)]
                    d = min(((x - X) ** 2 + (y - Y) ** 2) ** .5 for x, y in pts); best = d if best is None else min(best, d)
                if not check and i == 0: call({"op": "ink", "app": "Safari", "save": os.environ.get("S", "/tmp") + f"/ink/aim{len(row)}.jpg"}); print("  链接在", [round(v) for v in L], "正确位置", round(L[0] + fx), round(L[1] + fy), "画在", [round(v) for v in r])
                g = best is not None and best < tol; ok += g; row.append(f"{'✓' if g else '✗'}{best if best is None else round(best)}")
        m = call({"op": "meter"}); print("标注", f"{ok}/{N * len(Q)}", f"每件 {sum(sec) / len(sec):.1f}s", f"{m['n'] - m0['n']} 次 {m['yuan'] - m0['yuan']:.3f} 元", " ".join(row), flush=True)
finally: osa(f"close window id {new[0]}"); call({"op": "stop"})
