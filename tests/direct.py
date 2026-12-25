#!/usr/bin/env python3
"""发消息的开关开了就直接发，不再问；只让看的不发，说了先别发的还是问。没开的照旧先问。对着一个假的聊天窗口，不用模型。"""
import json, os, shutil, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
H = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab"); L = H + "/TurnLab"; D = os.environ.get("S", "/tmp"); G = D + "/TelegramLab"
if not os.path.exists(L) or os.path.getmtime(L) < os.path.getmtime(L + ".swift"): subprocess.run(["swiftc", "-O", "-o", L, L + ".swift"], check=True, stderr=subprocess.DEVNULL)
shutil.copy(L, G); ok = 0
S = [("没开：先问", [], "给小王发你好", "发送", True), ("开了：直接发", ["TelegramLab"], "给小王发你好", "发送", False), ("全部直接发", ["*"], "告诉他我晚点到", "发送", False), ("开的是别的应用：先问", ["QQ"], "给小王发你好", "发送", True),
     ("开了，只让看：不问也不发", ["TelegramLab"], "看看小王说了什么", "发送", None), ("开了，没明说要发：直接发", ["*"], "小王那边，我在路上了", "发送", False), ("开了，转发：直接发", ["*"], "把这条转给小李", "转发", False), ("没开，转发：先问", [], "把这条转给小李", "转发", True), ("开了，说了先不发：先问", ["TelegramLab"], "给小王写好，先不要发送", "发送", True), ("开了，但按钮是删除：先问", ["*"], "给小王发你好", "删除", True), ("放开了删除：直接删", ["#erase"], "把这条删了", "删除", False), ("放开了删除，但没说要删：先问", ["#erase"], "看看这条写了什么", "删除", True), ("放开了删除，但是永久删除：先问", ["#erase"], "把这条删了", "永久删除", True), ("放开了发帖：直接发", ["#post"], "评论一句写得好，发布", "发布", False), ("只放开了发帖，按钮是删除：先问", ["#post"], "把这条删了", "删除", True), ("全放开了，付款：不做", ["*", "#erase", "#run", "#settings", "#post"], "把钱付了", "立即支付", None), ("开了，但是发红包：先问", ["*"], "给小王发个红包", "发送红包", True)]
for name, places, goal, label, asks in S:
    call({"op": "direct", "places": places})
    for how in ("按钮", "回车"):
        if how == "回车" and label != "发送": continue
        p = subprocess.Popen([G, "0", "0", label], stderr=subprocess.DEVNULL); time.sleep(1.1); f = "/tmp/dive-TelegramLab.jsonl"; r = lambda: [json.loads(x) for x in open(f)]; x, y = r()[0]["button"]; out = {}
        t = threading.Thread(target=lambda: out.update(call({"op": "script", "app": "TelegramLab", "goal": goal, "lines": [f"click {x:.0f} {y:.0f}" if how == "按钮" else "key return"]}, 40))); t.start(); asked = ""; t0 = time.time()
        while t.is_alive() and time.time() - t0 < 8:
            time.sleep(.1); c = call({"op": "state"})["confirm"]
            if c: asked = c; call({"op": "deny"})
        t.join(); time.sleep(.2); did = any(z["ev"] in ("button", "key") for z in r()); p.kill(); p.wait()
        good = (not asked and not did) if asks is None else bool(asked) == asks and did != asks; ok += good; print("✓" if good else "✗", name, "｜", how, "｜问过:", asked or "没有", "｜发出去了:", did, "" if good else out)
print(ok, "/", sum(1 if s[3] != "发送" else 2 for s in S)); call({"op": "direct"})
