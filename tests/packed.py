#!/usr/bin/env python3
"""识别模型从哪来：安装包里带着就直接拿出来用；没带就自动下载；说过不要的不再自动下。
在 $S 里用另一个模型文件夹，不碰主人的模型。自动下载只看开没开始，马上停。"""
import os, shutil, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__)); os.environ["LANE"] = "8"
from ctl import call
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); D = os.environ["S"] + "/packed"; shutil.rmtree(D, ignore_errors=True); os.makedirs(D); app = D + "/Dive.app"; M = "qwen3-asr-0.6b"
own = os.path.expanduser(f"~/Library/Application Support/Dive/Ears/{M}"); ok = []
def t(n, v, i=""): ok.append(bool(v)); print("✓" if v else "✗", n, i, flush=True)
def up(folder):
    subprocess.run(["open", "-n", "-g", "--env", "DIVE_EARS=" + folder, app, "--args", "--dev", "--headless", "--lane=8"], check=True)
    for _ in range(100):
        try: return call({"op": "state"})["pid"]
        except Exception: time.sleep(.1)
def down(p):
    subprocess.run(["kill", str(p)])
    while subprocess.run(["kill", "-0", str(p)], capture_output=True).returncode == 0: time.sleep(.05)
subprocess.run(["cp", "-Rc", R + "/build/stage/Dive.app", app], check=True); p = 0
try:
    p = up(D + "/a"); r = call({"op": "provide", "declined": True, "wait": 1500}); t("说过不要的不自动下", r["progress"] < 0 and not r["installed"] and r["folder"].startswith(D), r["folder"][-20:])
    r = call({"op": "provide", "declined": False, "wait": 25000, "pause": 1}, 60); t("没带模型就自动开始下载", r["progress"] > 0, f"25 秒下了 {r['progress']:.0%}"); down(p)
    e = f"{app}/Contents/Resources/Ears/{M}"; os.makedirs(e)
    for f in ("model.gguf", "mmproj.gguf"): subprocess.run(["cp", "-c", f"{own}/{f}", e], check=True)
    subprocess.run(["codesign", "--force", "--sign", "Dive Local Signing", "--identifier", "local.dive.agent", "--options", "runtime", "--entitlements", R + "/Dive.entitlements", app], check=True, capture_output=True)
    p = up(D + "/b"); free = shutil.disk_usage(D).free; t0 = time.time(); r = call({"op": "provide", "wait": 100}); first = r["packed"]
    while time.time() - t0 < 30 and not call({"op": "ears"})["ready"]: time.sleep(.1)
    took = time.time() - t0; q = call({"op": "ears"}); r = call({"op": "provide", "wait": 10}); t("安装包里带着就直接能用", first and q["ready"] and r["installed"], f"{took:.1f} 秒后就在用 {q['model']}，多占硬盘 {max(0, free - shutil.disk_usage(D).free) / 1e6:.0f} MB")
finally:
    if p: down(p)
    subprocess.run(["/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister", "-u", app], capture_output=True); shutil.rmtree(D, ignore_errors=True)
print(f"{sum(ok)}/{len(ok)}")
