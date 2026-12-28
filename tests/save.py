#!/usr/bin/env python3
"""存盘窗口和子菜单，不发请求。save.py <Dive.app> <通道>"""
import os, shutil, subprocess as sp, sys, time
APP, LANE = sys.argv[1:3]; os.environ["LANE"] = LANE; H = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, H); from ctl import call
D = os.path.join(os.environ.get("S", "/tmp"), "savelab" + LANE); shutil.rmtree(D, ignore_errors=True); os.makedirs(D + "/目标 文件夹"); L = D + "/log.txt"
G = D + "/SaveLab"; shutil.copy(H + "/lab/SaveLab", G); p = sp.Popen([G, L, "50"], stderr=sp.DEVNULL)
sp.run(["open", "-n", "-g", APP, "--args", "--dev", "--headless", f"--lane={LANE}"])
for _ in range(40):
    time.sleep(.25)
    try: pid = call({"op": "state"}, 3)["pid"]; break
    except Exception: pass
time.sleep(.5); log = lambda: open(L).read() if os.path.exists(L) else ""; ok = n = 0
def run(*l): return call({"op": "script", "app": "SaveLab", "lines": list(l)}, 40)["r"]
def check(name, good, more=""):
    global ok, n; n += 1; ok += bool(good); print("✓" if good else "✗", name, "" if good else str(more)[:260])
try:
    r = run('menu "File" "New Calendar"'); check("只点到上一层菜单：说没成，并列出下一层", "On My Mac" in str(r) and "fail" in str(r).lower() or "什么都没有发生" in str(r), r); check("  也真的什么都没做", "新建日历" not in log(), log())
    r = run('menu "File" "New Calendar" "On My Mac"'); time.sleep(.3); check("写全就点得到", "新建日历：On My Mac" in log(), (r, log()))
    r = run('menus "File" "New Calendar"'); check("能看下一层有什么", "Work Account" in str(r), r)
    r = run("key cmd+d"); time.sleep(.3); check("平常的快捷键照旧走菜单", log().count("点了：Mark Done") == 1, (r, log()))
    r = run('menu "File" "没有这一项"'); check("没有的菜单项说没有", "没有" in str(r), r)
    r = run("key cmd+shift+s", "wait 900"); check("存盘窗口打开", "存盘窗口开了" in log(), (r, log()))
    r = run("key cmd+a", 'type "周报"'); a = r
    r = run("key cmd+shift+g", "wait 700", f'type "{D}/目标 文件夹"', "wait 500", "key return", "wait 800"); b = r
    r = run("key return", "wait 700"); time.sleep(.6); check("存进了指定的文件夹，名字也对", any(f.startswith("周报") for f in os.listdir(D + "/目标 文件夹")), (a, b, r, log()))
    check("不把存盘时的回车说成发了消息", "交出去" not in str((b, r)), (b, r))
    r = run('type "加一句"'); time.sleep(.3); print("  关掉存盘窗口以后打字：", str(r)[:120])
    print("  测试程序的记录：", log().replace("\n", "｜")); print("  细节：", *[str(x)[:420] for x in (a, b)], sep="\n    ")
finally:
    p.kill(); os.kill(pid, 15)
print(ok, "/", n)
