#!/usr/bin/env python3
"""平常说话一句都不能漏：连着说十几句（中间停一秒多）、轻声单独说一句、说得快、中间有停顿。走完整听写，只看听到了什么。用法：plainly.py 应用"""
import audioop, json, os, re, subprocess, sys, time, wave
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
D = os.environ.get("S", "/tmp") + "/plainly" + LANE; os.makedirs(D, exist_ok=True); T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl"); APP = sys.argv[1]
def clip(text, name, rms, rate="180"):
    f = f"{D}/{name}.wav"; subprocess.run(["say", "-v", "Tingting", "-r", rate, "-o", f, "--data-format=LEI16@16000", text], check=True); w = wave.open(f); b = w.readframes(w.getnframes()); return audioop.mul(b, 2, min(4, rms * 32768 / max(1, audioop.rms(b, 2))))
q = lambda s: b"\0\0" * int(16000 * s); L = ["今天天气真不错", "我昨天买了一本新书", "这个周末想去爬山", "晚上吃点什么好呢", "他说明天要下雨", "我的手机快没电了", "这首歌挺好听的", "那家店已经关门了", "孩子们在楼下玩", "我先把衣服收一下", "水烧开了", "路上有点堵车"]
S = {"连着 12 句": (L, q(.4) + b"".join(clip(x, f"a{i}", .05) + q(1.5) for i, x in enumerate(L))), "说得快": (L[:6], q(.4) + b"".join(clip(x, f"f{i}", .05, "270") + q(1.3) for i, x in enumerate(L[:6]))), "轻声说一句": (L[1:2], q(.4) + clip(L[1], "s", .004) + q(3)), "很轻地说两句": (L[2:4], q(.4) + b"".join(clip(x, f"w{i}", .0025) + q(2.5) for i, x in enumerate(L[2:4])) + q(1))}
z = lambda s: re.sub(r"[^\w]", "", s)
for name, (want, b) in S.items():
    f = f"{D}/run.wav"; w = wave.open(f, "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes(b); w.close(); at = os.path.getsize(T); call({"op": "stop"}); call({"op": "play", "app": APP, "file": f}, 120); time.sleep(1.2)
    r = [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="ignore").splitlines() if x[:1] == "{" and x[-1:] == "}"]; got = "".join(z(x.get("s", "")) for x in r if x["k"] == "heard"); miss = [x for x in want if sum(c in got for c in x) < len(x) * .7]
    print(f"{'✓' if not miss else '✗'} {name}：{len(want) - len(miss)}/{len(want)}，丢掉 {sum(x['k'] == 'backdrop' for x in r)}，另起一句 {sum(x['k'] == 'spoke_up' for x in r)}；漏了 {miss}；听到 {[x.get('s') for x in r if x['k'] == 'heard'][:14]}", flush=True); call({"op": "stop"})
