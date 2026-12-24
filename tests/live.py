#!/usr/bin/env python3
"""边说边做：话还没说完，前面说清楚的步骤是不是已经动手了。用合成语音，目标固定为计算器。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl"); D = os.environ.get("S", "/tmp")
subprocess.run(["open", "-g", "-a", "Calculator"]); time.sleep(1)
C = [("帮我点击计算器的清除键，然后算一下二十七乘以十三等于多少，算完把结果告诉我", "351"),
     ("帮我点击数字八，然后再点击加号，接着点击数字五，最后点一下等于", "13"),
     ("帮我点击数字九，不对，点击数字六，然后乘以七等于多少", "42"),
     ("你今天晚上回来吃饭吗，然后记得把门关一下，我先去忙了", None)]
good = 0
for i, (say, want) in enumerate(C):
    f = f"{D}/live{i}.aiff"; subprocess.run(["say", "-v", "Tingting", "-r", "190", "-o", f, say]); at = os.path.getsize(T)
    call({"op": "script", "app": "计算器", "lines": ["key escape", "key escape"]}); at = os.path.getsize(T)
    r = call({"op": "play", "app": "计算器", "file": f}); t = time.time()
    while time.time() - t < 14:
        time.sleep(.2)
        if not call({"op": "state"})["busy"]: break
    rows = [json.loads(l) for l in open(T).read()[0:0].splitlines()] or [json.loads(l) for l in open(T, "rb").read()[at:].decode().splitlines()]
    end = next((x["t"] for x in rows if x["k"] == "heard"), None); cmds = [x for x in rows if x["k"] == "cmd"]
    s = call({"op": "observe", "app": "计算器"})["text"]; said = call({"op": "state"})["said"][-1:]
    early = [x for x in cmds if end and x["t"] < end]
    if want is None: ok = not cmds
    else: ok = (want in s.replace(",", "").replace("\u200e", "") or want in str(said)) and len(early) > 0
    good += ok; print("✓" if ok else "✗", say); print(f"   说完前已做 {len(early)} 步，说完后 {len(cmds)-len(early)} 步" + (f"；第一步在说完前 {(end-early[0]['t'])/1000:.1f} 秒" if early else ""), "|", " / ".join(f"{(x['t']-end)/1000:+.1f}s {x['line'][:26]}" for x in cmds)[:420] if end else "没听到结尾")
    for x in rows:
        if x["k"] in ("live", "live_end", "chat", "heard", "done"): print("     ", x["k"], (x.get("s") or x.get("rest") or "")[:80])
print(f"{good}/{len(C)}")
