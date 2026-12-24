#!/usr/bin/env python3
"""做事途中补充一句：问话要马上答，动作要接着做，手上的事不能断。真实模型，目标固定为计算器。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
subprocess.run(["open", "-g", "-a", "Calculator"]); time.sleep(1); good = 0
C = [("算一下 27 乘以 13", .35, "Dive，做到哪一步了", "351", "say"), ("算一下 12 乘以 8", .35, "算完再减去 6", "90", None), ("算一下 45 加 5", .35, "不对，是 45 加 6", "51", None)]
for goal, wait, more, want, kind in C:
    call({"op": "script", "app": "计算器", "lines": ["key escape", "key escape"]}); at = os.path.getsize(T); n0 = len(call({"op": "state"})["said"])
    call({"op": "run", "app": "计算器", "text": goal}); time.sleep(wait); t = time.time() * 1000; call({"op": "overhear", "text": more})
    while time.time() * 1000 - t < 16000:
        time.sleep(.1)
        if not call({"op": "state"})["busy"]: break
    rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]; side = [r for r in rows if r["k"] == "side"]; s = call({"op": "observe", "app": "计算器"})["text"].replace(",", "").replace("\u200e", ""); st = call({"op": "state"}); said = st["said"][n0:]
    ok = (want in s or any(want in x for x in said)) and (kind is None or any(x["kind"] == "say" for x in side)); good += ok
    print("✓" if ok else "✗", goal, "+", more, "| 同时处理:", [(x["kind"], f"{x['ms']}ms") for x in side], "| 从补充到做完", f"{(rows[-1]['t']-t)/1000:.1f}s", "| 说过", [x[:40] for x in said], "|", " / ".join(r["line"][:22] + ("*" if r.get("side") else "") for r in rows if r["k"] == "cmd")[:260])
# 补充的是动作：应当提前想好，上一步一完就接着做
import http.server, threading
from board import H, LOG
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
subprocess.run(["open", "-g", "-a", "Safari", "http://127.0.0.1:18080/gate.html"]); time.sleep(2.5); LOG.clear(); at = os.path.getsize(T)
call({"op": "run", "app": "Safari", "text": "点一下刷新按钮"}); time.sleep(.35); call({"op": "overhear", "text": "然后按一下 end 键滚到页面最下面"}); t = time.time()
while time.time() - t < 14:
    time.sleep(.1)
    if not call({"op": "state"})["busy"]: break
rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]; c = [r for r in rows if r["k"] == "cmd"]
i = [k for k, r in enumerate(c) if r["line"].startswith("click")]; j = [k for k, r in enumerate(c) if r.get("side")]; ok = bool(i and j) and i[0] < j[0] and any("end" in r["line"] or "scroll" in r["line"] for r in c); good += ok
print("✓" if ok else "✗", "点刷新 + 然后滚到最下面 |", [(x["kind"], f"{x['ms']}ms") for x in rows if x["k"] == "side"], "|", " / ".join(r["line"][:26] + ("*" if r.get("side") else "") for r in c))
print(f"{good}/{len(C)+1}")
