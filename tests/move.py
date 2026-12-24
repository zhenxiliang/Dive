#!/usr/bin/env python3
"""点正在移动的目标准不准。看一眼 → 隔 0.7 秒（相当于模型的反应时间）→ 点。页面自己量点中没有。
用法：move.py [offon|lead|model]"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
HERE = os.path.dirname(os.path.abspath(__file__)); F = "/tmp/dive-move.jsonl"; P = None
def page(m, v, r=22):
    global P
    if P: P.kill(); P.wait()
    P = subprocess.Popen([HERE + "/lab/MoveLab", m, str(v), str(r)]); time.sleep(1.2)
def log(): return [json.loads(l) for l in open(F).read().splitlines()]
def round_(n, wait=.7):
    k = len(log())
    for _ in range(n):
        o = {}
        for _ in range(25):   # 点中后会变绿 1.5 秒，等它变回来
            o = call({"op": "observe", "app": "MoveLab"})
            if "red" in o: break
            time.sleep(.1)
        time.sleep(wait); call({"op": "script", "app": "MoveLab", "reuse": True, "lines": ["click %d %d" % tuple(map(round, o["red"]))]})
    time.sleep(.2); l = log()[k:]
    if len(l) != n: print(f"   注意：{n} 次里只有 {len(l)} 次点到了测试窗口")
    return l
what = sys.argv[1] if len(sys.argv) > 1 else "offon"
if what == "offon":
    for m, v in (("line", 150), ("line", 400), ("line", 800), ("sine", 300), ("fall", 300)):
        page(m, v)
        for on in (False, True):
            call({"op": "tune", "chase": on}); l = round_(8); a = sorted(x["ahead"] for x in l) or [0]
            print(f"{m} 每秒 {v} 点 | 跟踪{'开' if on else '关'} | 点中 {sum(x['hit'] for x in l)}/8 | 偏差中位 {sorted(x['d'] for x in l)[len(l)//2] if l else '-'}，沿运动方向 {a[len(a)//2]:+d}", flush=True)
elif what == "lead":
    page("line", 600)
    for k in (20, 40, 60, 80, 100):
        call({"op": "tune", "chase": True, "lead": k}); l = round_(8); a = sorted(x["ahead"] for x in l) or [0]; print(f"提前 {k}ms | 点中 {sum(x['hit'] for x in l)}/8 | 沿运动方向 {a[len(a)//2]:+d}（约 {a[len(a)//2]/600*1000:+.0f}ms）", flush=True)
else:
    for on in (False, True):
        page("line", 300, 26); call({"op": "tune", "chase": on}); n0 = len(log()); good = 0
        for _ in range(5):
            n = len(log()); call({"op": "run", "app": "MoveLab", "text": "点中那个正在移动的红色圆一次，左上角会显示点中几次"}); t = time.time()
            while time.time() - t < 12 and (time.time() - t < .5 or call({"op": "state"})["busy"]): time.sleep(.1)
            call({"op": "stop"}); time.sleep(.3); good += any(x["hit"] for x in log()[n:n + 1])
        print(f"DeepSeek 看图点 | 跟踪{'开' if on else '关'} | 第一下就点中 {good}/5，共点 {len(log()) - n0} 下", flush=True)
if P: P.kill()
