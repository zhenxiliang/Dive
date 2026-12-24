#!/usr/bin/env python3
"""只听主人的声音：先登记一个声音，再让别人下命令、插话。合成语音，目标固定为计算器。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl"); D = os.environ.get("S", "/tmp")
V = {"婷婷": "Tingting", "美佳": "Meijia", "Reed": "Reed (Chinese (China mainland))", "奶奶": "Grandma (Chinese (China mainland))"}
SCRIPT = "帮我打开微信，看看今天有没有新消息。然后把桌面上的文件整理一下，最后告诉我还有哪些没做完。今天天气不错，我想出去走走，顺便买杯咖啡。"
def tts(v, s, r=190):
    f = f"{D}/w_{v}_{abs(hash(s)) % 10**8 if False else sum(map(ord, s))}_{r}.wav"
    if not os.path.exists(f): subprocess.run(["say", "-v", V[v], "-r", str(r), "--data-format=LEI16@16000", "-o", f, s], check=True)
    return f
def mix(parts, name, noise=0.0):
    """parts: (声音, 句子) 或 停顿秒数"""
    inp, flt, n = [], "", 0
    for p in parts:
        if isinstance(p, (int, float)): inp += ["-f", "lavfi", "-t", str(p), "-i", "anullsrc=r=16000:cl=mono"]
        else: inp += ["-i", tts(*p)]
        flt += f"[{n}:a]aresample=16000,aformat=channel_layouts=mono" + (",silenceremove=start_periods=1:start_threshold=-45dB,areverse,silenceremove=start_periods=1:start_threshold=-45dB,areverse" if not isinstance(p, (int, float)) else "") + f"[a{n}];"; n += 1
    flt += "".join(f"[a{i}]" for i in range(n)) + f"concat=n={n}:v=0:a=1[m]" + (f";anoisesrc=r=16000:c=pink:a={noise}[z];[m][z]amix=inputs=2:duration=first:normalize=0[o]" if noise else "")
    f = f"{D}/{name}.wav"; subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *inp, "-filter_complex", flt, "-map", "[o]" if noise else "[m]", f], check=True); return f
def run(f):
    at = os.path.getsize(T); call({"op": "play", "app": "计算器", "file": f}); t = time.time()
    while time.time() - t < 7 and call({"op": "state"})["busy"]: time.sleep(.1)
    return [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]
if __name__ == "__main__":
    only = [a for a in sys.argv[1:] if a.isdigit()]
    subprocess.run(["open", "-g", "-a", "Calculator"]); time.sleep(.5); good = n = 0; noise = 0.01 if "noise" in sys.argv else 0
    for own, other in (("婷婷", "美佳"), ("美佳", "婷婷")):
        print(f"== 登记{own}，旁人是{other}", call({"op": "enroll", "file": mix([(own, SCRIPT)], f"en_{own}", noise)}))
        for i, (name, parts, want) in enumerate([
            ("主人下命令", [(own, "打开计算器")], "打开计算器"), ("旁人下命令", [(other, "打开计算器")], ""),
            ("主人说完旁人接话", [(own, "帮我点击数字七"), .3, (other, "你晚上想吃火锅还是烤肉")], "帮我点击数字七"),
            ("旁人先说主人再说", [(other, "你看见我的钥匙没有啊"), .3, (own, "帮我点击数字九")], "帮我点击数字九"),
        ]):
            if only and str(i) not in only: continue
            rows = run(mix([.3, *parts], f"c_{own}_{i}", noise)); h = [r for r in rows if r["k"] == "heard"]; acts = [r for r in rows if r["k"] in ("cmd", "quick")]
            f = lambda s: "".join(c for c in s.replace("9", "九").replace("7", "七") if c.isalnum())
            got = "".join(f(r["own"]) for r in h); ok = (got == f(want) or want and f(want) in got and len(got) <= len(f(want)) + 1) and bool(acts) == bool(want); n += 1; good += ok
            print("✓" if ok else "✗", name, "| 听到", [r["s"][:30] for r in h], "| 留下", [r["own"][:30] for r in h], [r["who"] for r in h], "| 动作", len(acts), "" if ok else h and h[-1].get("turns"))
    call({"op": "unenroll"}); print(f"{good}/{n}")
