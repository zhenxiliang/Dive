#!/usr/bin/env python3
"""完整流程：一句句说给它听（文字代替声音），看它有没有自己动手、有没有把前面那句一起捡起来。只能碰计算器。用真模型。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl")
subprocess.run(["open", "-g", "-a", "Calculator"]); time.sleep(1); call({"op": "run", "app": "计算器", "text": "按一下清除键"})
for _ in range(60):
    time.sleep(.2)
    if not call({"op": "state"})["busy"]: break
C = [(["二十七乘十三等于多少来着"], "你给我算一下", True, "二十七"), (["用这个计算器", "一百二十八除以四"], "怎么不动啊", True, "一百二十八"), (["刚才那个数再加上十"], "对，做吧", True, "加上十"), (["我想知道八十八的一半"], "我跟你说呢", True, "八十八"),
     (["老板刚才说什么来着"], "说下周一之前交", False, ""), (["这道题选什么"], "选 C 啊笨蛋", False, ""), (["这个杯子太小了"], "换个大的吧", False, ""), (["妈你先睡吧"], "我还得弄一会儿", False, "")]
ok = 0
for heard, s, want, must in C:
    call({"op": "stop"}); time.sleep(.3); at = os.path.getsize(T)
    for x in heard + [s]:
        call({"op": "overhear", "text": x}); t = time.time()
        while time.time() - t < 2.2: time.sleep(.1)
    t = time.time()
    while time.time() - t < 14 and call({"op": "state"})["busy"]: time.sleep(.2)
    r = [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="replace").splitlines() if x[:1] == "{"]; g = [x["goal"] for x in r if x["k"] == "turn"]; c = [x["line"] for x in r if x["k"] == "cmd"]
    did = [l for l in c if not l.startswith(("ignore", "look", "see"))]; good = bool(did) == want and (not must or any(must in x for x in g)); ok += good
    print("✓" if good else "✗", " / ".join(heard), "→", s, "| 任务:", g, "| 做了:", " ; ".join(c)[:170], flush=True)
call({"op": "stop"}); m = call({"op": "meter"}); print(f"{ok}/{len(C)}；请求 {m['n']} 次，{m['yuan']:.3f} 元")
