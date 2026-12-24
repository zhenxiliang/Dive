#!/usr/bin/env python3
"""听：把录音按真实速度放进完整的听写流程，看听成了什么、多久听完。不用大脑（本地假服务）。用法：hear.py [on|off] 录音…"""
import json, os, re, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl")
on = sys.argv[1] != "off"; r = call({"op": "ears", "on": on, **({"wait": True} if on else {})}); print(r)
subprocess.run(["open", "-g", "-a", "Calculator"]); time.sleep(.5)
port = 18999 + int(LANE or 0); open(f"/tmp/hear_plan{LANE}.json", "w").write("[]")
m = subprocess.Popen([sys.executable, os.path.join(os.path.dirname(__file__), "mock.py"), str(port), f"/tmp/hear_plan{LANE}.json", f"/tmp/hear_mock{LANE}.log"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(.4)
call({"op": "mock", "port": port}); Q = []
try:
    for f in sys.argv[2:]:
        at = os.path.getsize(T); p = call({"op": "play", "app": "计算器", "file": os.path.abspath(f)}, 90); time.sleep(.15); call({"op": "stop"})
        rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="replace").splitlines() if x[:1] == "{" and x[-1:] == "}"]
        h = [x for x in rows if x["k"] == "heard"]; rd = [x for x in rows if x["k"] == "read"]; other = [x["k"] for x in rows if x["k"] in ("ears_late", "ears_gone", "nothing", "voice_error")]
        Q += [x["quiet"] for x in h]
        fin = [x for x in rows if x["k"] == "read" and x.get("pass") == "last"]
        print(os.path.basename(f), "|", " ‖ ".join(x["s"] for x in h), "| 停顿后", [x["quiet"] for x in h], "| 读了", len(rd), "次", "定稿时", [(x["ms"], x["inside"], x["wait"]) for x in fin][-2:], other or "", p.get("error", ""))
finally: m.kill()
Q.sort(); print("说完到定稿 中位", Q[len(Q) // 2] if Q else None, "ms")
