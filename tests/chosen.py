#!/usr/bin/env python3
"""删除以前问的那一句：数对没有，有没有把侧边栏算进去，屏幕上还画不画框。用假的文件列表，不用模型；一律拒绝。画面存到 $S/chosen/。"""
import json, os, shutil, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
D = os.environ.get("S", "/tmp") + "/chosen"; os.makedirs(D, exist_ok=True); H = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab"); ok = []
def t(n, v, i=""): ok.append(bool(v)); print("✓" if v else "✗", n, i, flush=True)
L = H + "/FileLab"
if not os.path.exists(L) or os.path.getmtime(L) < os.path.getmtime(L + ".swift"): subprocess.run(["swiftc", "-O", "-o", L, L + ".swift"], check=True, stderr=subprocess.DEVNULL)
G = f"{D}/Pick{LANE}Lab"; subprocess.run(["rm", "-f", G]); shutil.copy(L, G); p = subprocess.Popen([G, "90", "side"], stderr=subprocess.DEVNULL); time.sleep(2); A = f"Pick{LANE}Lab"
try:
    for _ in range(20):
        if call({"op": "pin", "app": A}).get("pid") == p.pid: break
        time.sleep(.3)
    else: sys.exit("测试窗口没有钉住")
    call({"op": "observe", "app": A}); r = call({"op": "stakes"}); t("只算那个列表里选中的", r["count"] == 30 and "桌面" not in r["names"] and not r["points"], r["asks"])
    got = {}; w = threading.Thread(target=lambda: got.update(call({"op": "script", "app": A, "lines": ["key cmd+delete"]}, 40))); w.start(); q = ""
    for _ in range(60):
        time.sleep(.1); q = call({"op": "state"})["confirm"]
        if q: break
    time.sleep(.3); call({"op": "ink", "app": A, "save": D + "/窗口.jpg"}); ink = call({"op": "ink"})["places"]; t("问的时候屏幕上什么也不画", q and not ink, f"{q}；画了 {len(ink)} 处"); s = call({"op": "state"})["status"]
    for n, c in (("删很多", q), ("删一个", "删除：租房合同 2022.pdf"), ("发消息", "在微信发送：明天的会改到下午三点，材料我晚上发你"), ("没有名字", "删除选中的内容")): call({"op": "draw_bar", "task": "把桌面上的截图删掉", "status": s, "confirm": c, "save": f"{D}/{n}.png"})
    call({"op": "deny"}); w.join(); ev = [json.loads(x) for x in open(f"/tmp/dive-{A}.jsonl")]; t("拒绝以后什么也没删", not any(x["ev"] == "删除" for x in ev))
finally: call({"op": "stop"}); p.kill()
print(f"{sum(ok)}/{len(ok)}")
