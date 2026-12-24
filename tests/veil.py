#!/usr/bin/env python3
"""窗口里藏着的登录页不该算数，露在外面的才算。不用模型，不花钱。"""
import os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
HERE = os.path.dirname(os.path.abspath(__file__)); ok = []
def t(n, good, info=""): ok.append(good); print("✓" if good else "✗", n, info)
for mode in ("back", "front", "both"):
    p = subprocess.Popen([HERE + "/lab/VeilLab", mode, "30"])
    try:
        time.sleep(3); call({"op": "observe", "app": "VeilLab"}); time.sleep(.5); r = call({"op": "observe", "app": "VeilLab"}); x = r["text"]
        if mode == "back":
            t("登录页藏在后面：不算有密码框", not r["secure"] and r["buried"] == 1, f"藏着 {r['buried']} 页")
            t("照样发截图", "size" in r); t("只读到露着的那页", "新建项目" in x and "短信登录" not in x, f"读控件 {r['ax_ms']}ms")
        elif mode == "both":
            t("两页都藏着：都不算，照样发截图", not r["secure"] and r["buried"] == 2 and "size" in r, f"藏着 {r['buried']} 页"); t("读得到外面的字", "今日安排" in x and "短信登录" not in x and "新建项目" not in x)
        else:
            t("登录页露在前面：不发截图", r["secure"] and "size" not in r)
            t("说清楚看不到画面", "窗口里有密码框，画面不发给你" in x); t("后面那页不算", "新建项目" not in x)
    finally: p.kill()
print(f"{sum(ok)}/{len(ok)}")
