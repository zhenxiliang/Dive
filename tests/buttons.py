#!/usr/bin/env python3
"""浮条上每个按钮点下去到底有没有用。Dive 不在前台，和真实使用时一样。"""
import os, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
ok = []
def t(n, good, info=""): ok.append(good); print("✓" if good else "✗", n, info)
for how in ("post", "pid"):
    r = call({"op": "press", "how": how, "at": [[37, 34]]}); t(f"点麦克风 → 开麦（{how}）", "麦克风开" in r["r"][0] and r["voice"], r["r"][0][:28]); time.sleep(.3)
    r = call({"op": "press", "how": how, "at": [[37, 34], [37, 34]]}); t("再点一次 → 关麦", "麦克风开" in r["r"][0] and "麦克风关" in r["r"][1] and not r["voice"]); time.sleep(.3)
for w in (0, 30, 90, 160): r = call({"op": "press", "wait": w, "at": [[37, 34], [37, 34]]}); t(f"间隔 {w}ms 连点两下 → 真的关了", not r["voice"], "" if not r["voice"] else "麦克风还开着"); time.sleep(.2)
r = call({"op": "press", "wait": 60, "at": [[37, 34]] * 3}); t("连点三下 → 真的开着", r["voice"]); time.sleep(.3)
r = call({"op": "press", "at": [[404, 34]]}); t("点键盘 → 出现输入框", "打字开" in r["r"][0]); time.sleep(.3)
r = call({"op": "press", "at": [[441, 34]]}); t("点齿轮 → 打开设置", r["settings"] == 1); time.sleep(.3)
r = call({"op": "press", "ask": True, "at": [[428, 78]]}); t("点“确认”", r["answer"] == "确认", r["answer"]); time.sleep(.3)
r = call({"op": "press", "ask": True, "at": [[372, 78]]}); t("点“取消”", r["answer"] == "取消", r["answer"])
t("气泡上点关闭", call({"op": "press_close"})["closed"])
print(f"{sum(ok)}/{len(ok)}")
