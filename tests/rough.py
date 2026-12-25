#!/usr/bin/env python3
"""录像里出过的毛病重演一遍：做到一半叫停、纠正、插话，等着的时候说别的事，分两口气口述。用假窗口和真模型。用法：rough.py [录音目录]"""
import json, os, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
import seven as V
from ctl import call, LANE
D = os.environ.get("S", "/tmp") + "/rough"; os.makedirs(D, exist_ok=True); V.D = D; T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl"); ok = []
def t(n, v, i=""): ok.append(bool(v)); print("✓" if v else "✗", n, i, flush=True)
st = lambda: call({"op": "state"}); say = lambda x: call({"op": "overhear", "text": x}); rows = lambda at: V.rows(at)
def idle(cap=40):
    t0 = time.time()
    while time.time() - t0 < cap:
        s = st()
        if s["confirm"]: call({"op": "deny"})
        if not s["busy"]: time.sleep(.9); s = st()
        if not s["busy"]: return time.time() - t0 - .9
        time.sleep(.15)
    return cap
def busy(cap=6):
    t0 = time.time()
    while time.time() - t0 < cap and not st()["busy"]: time.sleep(.03)
m0 = call({"op": "meter"}); call({"op": "direct"}); w = V.Web("https://books.toscrape.com/", "Rough"); V.pin(w.name, w.p.pid)
try:
    at = os.path.getsize(T); say("把这一页的书按价格从低到高列成一张表画出来"); busy(); time.sleep(1.2); t0 = time.time(); say("好，这些任务先停下吧，先停下"); time.sleep(.6); t("做到一半叫停", not st()["busy"], f"{time.time() - t0:.1f} 秒内停下"); time.sleep(2.5); t("停了就不再接着做", not st()["busy"] and not call({"op": "ink"})["places"])
    had = len(st()["said"]); at = os.path.getsize(T); say("这一页最便宜的书是哪本，点进去看看它还有没有货"); busy(); time.sleep(1.3); say("不是最便宜的，我说的是 Sharp Objects 那本"); sec = idle(); r = rows(at); said = " ".join(st()["said"][had:]); url = w.do("js location.href")
    t("纠正它，马上改做对的", "sharp-objects" in url, f"{sec:.1f} 秒；{[x['kind'] for x in r if x['k'] == 'side']}；做了几件 {sum(x['k'] == 'turn' for x in r)}；说：{said[-90:]}")
    p, n = V.app("DeskLab", "Down", "down", 200, 90); V.pin(n, p.pid); at = os.path.getsize(T); say("一直等到它下载完"); busy(); time.sleep(7); t0 = time.time(); say("现在帮我算一下二十七乘十三等于多少"); had = len(st()["said"]); sec = 0
    while time.time() - t0 < 25 and not any("351" in str(x) for x in st()["said"][had - 1:]) and "351" not in st()["status"]: time.sleep(.2)
    t("等着的时候说别的事，马上做", time.time() - t0 < 8, f"{time.time() - t0:.1f} 秒；{[x['k'] + ':' + x.get('kind', '') for x in rows(at) if x['k'] in ('side', 'moved_on', 'switch')]}"); call({"op": "stop"})
    at = os.path.getsize(T); say("下载完了告诉我"); busy(); time.sleep(6); say("先帮我算一下十二乘十二"); time.sleep(9); s = st(); t("要通知的，插完话接着盯", s["busy"] and any("144" in str(x) for x in s["said"][-3:]), f"{[x['k'] for x in rows(at) if x['k'] in ('switch', 'back', 'moved_on')]}"); call({"op": "stop"}); p.kill(); p.wait()
    V.pin(w.name, w.p.pid); w.go("https://www.python.org/"); sec = []
    for x in ("画一只鹈鹕骑自行车", "画两只小猪一起装扮圣诞树", "小猪有点丑，改成小兔子"):
        r = V.say(x, 45); sec.append((round(r["sec"], 1), r["n"]))
    t("不擦掉接着画、再改一次，都不反复检查", all(n <= 3 for _, n in sec), str(sec)); call({"op": "ink", "on": "light", "save": D + "/兔子.jpg"}); say("擦掉"); time.sleep(1)
    if len(sys.argv) > 1:
        c = sys.argv[1]
        for f, want in (("朗1", "Longbridge"), ("朗2", "Longbridge"), ("朗3", "Longbridge"), ("云", "Claude")):
            r = call({"op": "hark", "file": f"{c}/{f}.wav", "twice": 1}, 60); t(f"真实录音 {f}", want.lower() in r["own"].lower().replace(" ", ""), r["own"])
finally: call({"op": "stop"}); [x.kill() for x in V.live]
m = call({"op": "meter"}); print(f"{sum(ok)}/{len(ok)}；请求 {m['n'] - m0['n']} 次，{m['yuan'] - m0['yuan']:.3f} 元")
