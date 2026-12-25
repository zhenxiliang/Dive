#!/usr/bin/env python3
"""电脑外放视频时：喇叭里一句接一句的话不该当成主人在说，也不该一句句去问模型；这时候主人正常说一句，照样要听见、去做。
录音是合成的：很轻的一串当视频，正常音量的一句当主人。走完整的听写，判断用真模型。用法：backdrop.py"""
import audioop, json, os, subprocess, sys, time, wave
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
D = os.environ.get("S", "/tmp") + "/backdrop"; os.makedirs(D, exist_ok=True); T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl"); APP = sys.argv[1] if len(sys.argv) > 1 else "访达"
V = ["今天我们来聊一聊这部电影的结局", "很多人看完以后都没有看懂", "主角其实早就知道真相了", "他只是不愿意说出来", "你们注意看这个镜头", "桌子上放着一张旧照片", "这就是导演留下的线索", "我们再往后看", "这里的音乐也变了", "说明他的心情不一样了", "好我们继续看下一段", "这个地方特别关键"]
def clip(text, name, voice, rms):
    f = f"{D}/{name}.wav"; subprocess.run(["say", "-v", voice, "-o", f, "--data-format=LEI16@16000", text], check=True); w = wave.open(f); b = w.readframes(w.getnframes()); return audioop.mul(b, 2, min(4, rms * 32768 / max(1, audioop.rms(b, 2))))
quiet = lambda s: b"\0\0" * int(16000 * s); far = [clip(x, f"v{i}", "Meijia", float(os.environ.get("FAR", ".002"))) for i, x in enumerate(V)]; near = [clip(x, f"n{i}", "Tingting", .06) for i, x in enumerate(["往下滚一点", "这个页面讲了什么"])]
S = {"只放视频": b"".join(x + quiet(.35) for x in far), "视频里主人说两句": b"".join(x + quiet(.35) for x in far[:6]) + near[0] + quiet(1.2) + b"".join(x + quiet(.35) for x in far[6:]) + near[1] + quiet(1.2), "只有主人说": quiet(.5) + near[0] + quiet(2.5) + near[1] + quiet(1)}
for name, b in S.items():
    f = f"{D}/run.wav"; w = wave.open(f, "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes(b); w.close(); at = os.path.getsize(T); call({"op": "stop"}); call({"op": "play", "app": APP, "file": f}, 120); time.sleep(1.5)
    r = [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="ignore").splitlines() if x[:1] == "{" and x[-1:] == "}"]; n = lambda k: sum(x["k"] == k for x in r)
    print(f"{name}（{len(b) / 32000:.0f} 秒）：听到 {n('heard')} 句，当背景丢掉 {n('backdrop')} 句，读成空白 {n('nothing')}，问模型 {n('aim')} 次；去做的：{[x['goal'] for x in r if x['k'] == 'turn']}", flush=True); call({"op": "stop"})
