#!/usr/bin/env python3
"""窗口被挡住时单独截的那张图，和它露在外面时截的一样不一样：同一个位置在两张图上要在同一处，不能留黑边。不用模型。
用一张画着方格的本地网页，看四个角附近的色块落在哪。"""
import os, shutil, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
from PIL import Image
D = os.environ.get("S", "/tmp"); H = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab"); G = f"{D}/Grid{LANE}Lab"
page = "data:text/html,<body style='margin:0;background:white'>" + "".join(f"<div style='position:fixed;{a}:40px;{b}:40px;width:40px;height:40px;background:rgb({c})'></div>" for a, b, c in (("top", "left", "255,0,0"), ("top", "right", "0,200,0"), ("bottom", "left", "0,0,255"), ("bottom", "right", "200,0,200")))
subprocess.run(["rm", "-f", G]); shutil.copy(H + "/WebLab", G); p = subprocess.Popen([G, page, "120"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(2.5); ok = 0
def find(f):
    im = Image.open(f).convert("RGB"); w, h = im.size; px = im.load(); out = []
    for c in ((255, 0, 0), (0, 200, 0), (0, 0, 255), (200, 0, 200)):
        q = [(x, y) for y in range(0, h, 4) for x in range(0, w, 4) if sum(abs(a - b) for a, b in zip(px[x, y], c)) < 190]
        out.append((round(sum(x for x, _ in q) / len(q) / w * 1000), round(sum(y for _, y in q) / len(q) / h * 1000)) if q else None)
    return out
try:
    call({"op": "pin", "app": f"Grid{LANE}Lab"}); r = []
    for on in (False, True):
        call({"op": "alone", "on": on}); call({"op": "stop"}); time.sleep(.3); call({"op": "observe", "app": f"Grid{LANE}Lab"}); time.sleep(.6); call({"op": "observe", "app": f"Grid{LANE}Lab", "save": f"{D}/hidden{int(on)}.jpg"}); r.append(find(f"{D}/hidden{int(on)}.jpg"))
    print("露着：", r[0]); print("挡住：", r[1]); d = [abs(a[k] - b[k]) for a, b in zip(*r) if a and b for k in (0, 1)]; ok = len(d) == 8 and max(d) <= 6; print("✓" if ok else "✗", f"四个角最多差 {max(d) if d else '找不到'}/1000")
finally: call({"op": "alone", "on": False}); p.kill()
sys.exit(0 if ok else 1)
