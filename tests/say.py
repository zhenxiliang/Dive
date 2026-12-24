#!/usr/bin/env python3
"""从话音落下到第一个动作要多久。合成语音，目标固定为计算器。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
T = os.path.expanduser("~/Library/Logs/Dive/test{LANE}.jsonl".replace("{LANE}", LANE)); D = os.environ.get("S", "/tmp")
subprocess.run(["open", "-g", "-a", "Calculator"]); time.sleep(1)
C = {"简单指令": ["打开计算器", "帮我打开计算器吧", "你现在打开一下计算器", "帮我启动计算器"], "普通任务": ["点击计算器的数字七", "帮我点击数字九", "点一下加号按钮", "帮我算一下三加五"]}
for kind, l in C.items():
    out = []
    for i, s in enumerate(l * 2):
        f = f"{D}/say_{kind}_{i % len(l)}.aiff"
        if not os.path.exists(f): subprocess.run(["say", "-v", "Tingting", "-r", "200", "-o", f, s])
        at = os.path.getsize(T); call({"op": "play", "app": "计算器", "file": f}); t = time.time()
        while time.time() - t < 8 and call({"op": "state"})["busy"]: time.sleep(.1)
        rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]
        h = next((r for r in rows if r["k"] == "heard"), None); c = next((r for r in rows if r["k"] in ("cmd", "quick") and not str(r.get("line", "")).startswith(("look", "see"))), None)
        g = next((r for r in rows if r["k"] == "gen"), None)
        if h and c: out.append(c["t"] - c.get("run", 0) - (h["t"] - h["quiet"]))
        if "-v" in sys.argv or not c: print("   ", s, "→", out[-1] if h and c else "没有动作", f"看屏{g['obs']} 首字{g['ttft']} 首条{g['line']}" if g else "", [r["k"] for r in rows if r["k"] in ("spec_hit", "spec_miss", "chat", "live")])
    out.sort(); print(f"{kind}: 话音落下到第一个动作，中位 {out[len(out)//2]}ms，最快 {out[0]}，最慢 {out[-1]}，n={len(out)}")
