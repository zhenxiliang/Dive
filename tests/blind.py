#!/usr/bin/env python3
"""隐藏副本只许看指定的窗口。指定的那个没了，就什么都不能看：不截图，也不提主人开着的窗口。不发请求，只看它会拿什么去发。"""
import os, shutil, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
D = os.environ.get("S", "/tmp"); G = D + "/BlindLab"; shutil.copy(os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab/ChatLab"), G)
p = subprocess.Popen([G, "30"], stderr=subprocess.DEVNULL); time.sleep(1.5); call({"op": "pin", "app": "BlindLab"})
a = call({"op": "sees"}); p.kill(); p.wait(); time.sleep(1.2); b = call({"op": "sees"}); ok = 0
for name, good in [("窗口在：看得到它", a["shot"] and a["pid"] == p.pid), ("窗口在：只提它自己", a["windows"].count("「") <= 1 and "BlindLab" in a["windows"]), ("窗口没了：不截图", not b["shot"]), ("窗口没了：没有目标", b["pid"] == 0), ("窗口没了：不提别的窗口", "「" not in b["windows"])]:
    ok += bool(good); print("✓" if good else "✗", name)
print(ok, "/ 5")
