#!/usr/bin/env python3
"""在真的 Safari 里划线准不准：划几处有代表性的字，看线落在那一行的什么地方，存图到 $S/marks/ 自己看。只看不动，不用模型。"""
import os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
from long import osa
D = os.environ.get("S", "/tmp") + "/marks"; os.makedirs(D, exist_ok=True)
for k, (u, l) in enumerate({"https://github.com/ggml-org/llama.cpp": ["LLM inference in C/C++", "Custom properties", "13,7", "Notifications", "Pull requests"], "https://zh.wikipedia.org/zh-cn/Kindle": ["跳转到内容", "Kindle这个名字是", "Amazon于2007", "命名和历史"]}.items()):
    old = set(osa("get id of every window").split(", ")); subprocess.run(["open", "-g", "-a", "Safari", u])
    for _ in range(40):
        time.sleep(.2); new = [w for w in osa("get id of every window").split(", ") if w and w not in old]
        if new: break
    time.sleep(4.5); call({"op": "pin", "app": "Safari"})
    try:
        print(call({"op": "script", "app": "Safari", "lines": ["clear", "sheet"] + [f'ink <mark from="{x}" stroke="red" style="{"highlight" if i == 0 else "underline"}"/>' for i, x in enumerate(l)] + ["sheet end"]}, 60)["r"][-1]); time.sleep(.5); call({"op": "ink", "app": "Safari", "save": f"{D}/{k}.jpg"}); call({"op": "script", "app": "Safari", "lines": ["clear"]})
    finally: osa(f"close window id {new[0]}")
