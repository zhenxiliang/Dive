#!/usr/bin/env python3
"""第一次打开：没有识别模型时的两屏、浮条上的进度、没装系统中文听写时怎么办。在 $S 里用另一个模型文件夹，不碰主人的模型。
真的从网上开始下，几秒就停；系统听写是假装没有，不卸也不装。画面存到 $S/welcome/，要自己看。"""
import glob, os, shutil, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__)); os.environ["LANE"] = "8"
from ctl import call
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); D = os.environ["S"] + "/welcome"; shutil.rmtree(D, ignore_errors=True); os.makedirs(D); ok = []; LATER, GO, OK_ = [458, 430], [552, 430], [556, 430]
def t(n, v, i=""): ok.append(bool(v)); print("✓" if v else "✗", n, i, flush=True)
subprocess.run(["open", "-n", "-g", "--env", "DIVE_EARS=" + D + "/ears", R + "/build/stage/Dive.app", "--args", "--dev", "--headless", "--lane=8"], check=True)
for _ in range(100):
    try: pid = call({"op": "state"})["pid"]; break
    except Exception: time.sleep(.1)
try:
    call({"op": "provide", "wait": 200}); r = call({"op": "welcome", "wait": 5000, "press": [GO, OK_], "save": D + "/a"}, 60)["steps"]
    t("自己开始下，说得出从哪下", r[0]["progress"] > 0 and r[0]["source"], f"5 秒下了 {r[0]['progress']:.1%}，从{r[0]['source']}"); t("点“后台下载”接着下", r[0]["fits"] == 480 and r[1]["progress"] > r[0]["progress"] and not r[1]["closed"] and open(D + "/a0.png", "rb").read() != open(D + "/a1.png", "rb").read(), f"{[(x['fits'], round(x['progress'], 4), x['closed']) for x in r]}"); t("点“知道了”关掉，还在下", r[2]["closed"] and r[2]["progress"] > r[1]["progress"])
    for n, k in (("空着", dict(idle=True, status="在听")), ("做事时", dict(task="把桌面上的截图归到一个文件夹", status="正在看访达")), ("听错了", dict(idle=True, offer="明天去不去", status="没当成要做的事"))): call({"op": "draw_bar", "save": f"{D}/浮条{n}.png", **k})
    call({"op": "draw_settings", "page": "声音", "height": 560, "save": D + "/设置.png"})
    r = call({"op": "welcome", "wait": 700, "press": [LATER], "save": D + "/b"}, 60)["steps"]; time.sleep(.5); s = call({"op": "provide", "wait": 1500}); t("点“先不下”就停，再打开也不下", r[-1]["declined"] and s["progress"] < 0, f"{r[-1]['declined']} {s['progress']} {s['note']}")
    call({"op": "provide", "declined": False, "wait": 100, "pause": 1}); time.sleep(.5)
    for h in ("metered", "offline"): call({"op": "welcome", "wait": 400, "held": h, "save": f"{D}/{h}"})
    call({"op": "welcome", "wait": 10, "held": ""})
    # 没装系统的中文听写。
    f = D + "/say.wav"; subprocess.run(["say", "-v", "Tingting", "-o", f, "--data-format=LEI16@16000", "今天天气真不错"], check=True); log = os.path.expanduser("~/Library/Logs/Dive/test8.jsonl"); at = os.path.getsize(log)
    s = call({"op": "dictation", "seconds": 4}); got = {}; w = threading.Thread(target=lambda: got.update(call({"op": "play", "app": "访达", "file": f}, 60))); w.start(); time.sleep(2); call({"op": "draw_bar", "idle": True, "status": call({"op": "task"})["status"], "save": D + "/浮条装听写.png"}); mid = call({"op": "task"})["status"]; w.join(); new = open(log, "rb").read()[at:].decode(errors="ignore")
    t("没有系统听写：自己装，装好就听见", s["missing"] and "装好就能说" in mid and got.get("ok") and '"heard"' in new, mid)
    call({"op": "dictation", "seconds": -1}); r = call({"op": "play", "app": "访达", "file": f}, 60); t("装不上：说清楚，可以先打字", "打字" in r.get("error", ""), r.get("error", "")); s = call({"op": "dictation"}); r = call({"op": "play", "app": "访达", "file": f}, 60); t("之后有了，照常能听", not s["missing"] and r.get("ok"))
    from PIL import Image
    for g in glob.glob(D + "/*.png"):  # 底色是透明的，垫上窗口的灰
        a = Image.open(g).convert("RGBA"); b = Image.new("RGBA", a.size, (236, 236, 236, 255)); b.alpha_composite(a); b.convert("RGB").save(g)
finally:
    call({"op": "stop"}); subprocess.run(["kill", str(pid)]); shutil.rmtree(D + "/ears", ignore_errors=True)
print(f"{sum(ok)}/{len(ok)}")
