#!/usr/bin/env python3
"""按住拖动：网页 6 种、原生窗口 4 种。不用模型，不花钱。都在后台做，不碰真鼠标。"""
import http.server, os, re, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__)); HERE = os.path.dirname(os.path.abspath(__file__))
from board import H, LOG
from ctl import call
from hands import mouse, front
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
ok = []; m0 = mouse(); f0 = front()
def last(k): return next((l[k] for l in reversed(LOG) if k in l), None)
def go(app, line):
    # 测试里只能拒绝借用鼠标，绝不同意
    def no():
        for _ in range(60):
            time.sleep(.1)
            if call({"op": "state"})["confirm"]: asked.append(1); call({"op": "deny"}); return
    asked = []; t = threading.Thread(target=no, daemon=True); t.start(); r = call({"op": "script", "app": app, "lines": [line]}, 40)["r"][0]; time.sleep(.3); return r, bool(asked) or "没有同意" in r
def check(n, v, r): ok.append(bool(v)); print("✓" if v else "✗", n, "|", r[:130])
if "native" not in sys.argv:
    subprocess.run(["open", "-g", "-a", "Safari", "http://127.0.0.1:18080/drag.html"]); time.sleep(2)
    r, _ = go("Safari", 'drag "滑块旋钮" by 250 0'); check("网页：自制滑块", (last("slider") or 0) > 20, r + f" 到 {last('slider')}")
    t = call({"op": "observe", "app": "Safari"})["text"]; n = re.search(r"#(\d+) slider", t); r, _ = go("Safari", f"slide #{n.group(1)} 70" if n else "look"); t = call({"op": "observe", "app": "Safari"})["text"]; check("网页：音量滑块调到 70%", re.search(r'slider "[^"]*" = "(6[89]|7[012])', t), r)
    r, _ = go("Safari", 'drag "第一项" to "第三项"'); check("网页：列表排序（要按住一会儿）", (last("list") or [""])[-1] == "第一项", r + f" {last('list')}")
    r, _ = go("Safari", 'drag "卡片甲" to "已完成"'); check("网页：看板卡片", last("card") == "done", r + f" {last('card')}")
    r, _ = go("Safari", 'drag "旋钮0" by 120 0'); check("网页：按移动量计算的旋钮", (last("dial") or 0) > 60, r + f" {last('dial')}")
    r, a = go("Safari", 'drag "可拖文件" to "放到这里"'); check("网页：系统级拖放，后台做不到时会先问能不能借鼠标", last("drop") or a, r + (" 问过" if a else " 没问"))
if "web" not in sys.argv:
    b = HERE + "/lab/DragLab";
    if not os.path.exists(b) or os.path.getmtime(b) < os.path.getmtime(b + ".swift"): subprocess.run(["swiftc", "-O", b + ".swift", "-o", b], check=True)
    p = subprocess.Popen([b]); time.sleep(1.5)
    try:
        def st(): t = call({"op": "observe", "app": "DragLab"})["text"]; return t, {k: v for k, v in re.findall(r"([sxydr])=(\S+?)[ 」]", t)}
        t, a = st(); n = re.search(r"#(\d+) slider", t); print(t[:500]) if not n else None; r, _ = go("DragLab", f"slide #{n.group(1)} 75"); t, b1 = st(); check("原生：滑块调到 75%", abs(int(b1["s"]) - 150) < 6, r + f" {b1}")
        r, _ = go("DragLab", 'drag "方块" by 300 0'); t, b2 = st(); check("原生：拖方块", int(b2["x"]) - int(b1["x"]) > 120, r + f" x={b2['x']}")
        r, _ = go("DragLab", "drag 500 527 to 700 527"); t, b3 = st(); check("原生：拖分栏线", abs(int(b3["d"]) - int(b2["d"])) > 60, r + f" d={b3['d']}")
        r, a = go("DragLab", 'drag "甲" to "丙"'); t, b4 = st(); check("原生：列表排序是系统级拖放，做不到时会先问", b4["r"] != "甲乙丙丁" or a, r + f" {b4['r']}" + (" 问过" if a else " 没问"))
    finally: p.terminate()
print("真鼠标没动" if mouse() == m0 else f"鼠标位置变了 {m0}→{mouse()}（可能是你在用）", "| 前台没变" if front() == f0 else f"| 前台变了 {f0}→{front()}"); print(f"{sum(ok)}/{len(ok)}")
