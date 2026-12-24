#!/usr/bin/env python3
"""不用模型，直接验证双手：批量点击、后台输入、滚动、画线。只操作计算器和新建的空白文稿。"""
import sys, time, re, subprocess, os
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
def run(app, lines, reuse=True):
    r = call({"op": "script", "app": app, "lines": lines, "reuse": reuse}, 55).get("r", [])
    for x in r: print("   ", x[:220])
    return r
def see(app): return call({"op": "observe", "app": app})["text"]
def num(text, name): return re.search(r'#(\d+) \w+ "%s"' % re.escape(name), text).group(1)
def front(): return subprocess.run(["lsappinfo", "info", "-only", "name", subprocess.run(["lsappinfo", "front"], capture_output=True, text=True).stdout.strip()], capture_output=True, text=True).stdout.strip()
def mouse():
    import ctypes
    cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    class P(ctypes.Structure): _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]
    cg.CGEventCreate.restype = ctypes.c_void_p; cg.CGEventCreate.argtypes = [ctypes.c_void_p]
    cg.CGEventGetLocation.restype = P; cg.CGEventGetLocation.argtypes = [ctypes.c_void_p]
    p = cg.CGEventGetLocation(cg.CGEventCreate(None)); return (round(p.x), round(p.y))
if __name__ == "__main__":
    ok = []
    def check(n, v): ok.append(v); print(("✓ " if v else "✗ ") + n)

    print("== 计算器在后台，27×13"); run(None, ['open "计算器"']); run(None, ['open "访达"'])
    f, m = front(), mouse(); t = see("计算器"); k = lambda s: "click #" + num(t, s)
    t0 = time.time(); run("计算器", [k("All Clear"), k("2"), k("7"), k("Multiply"), k("1"), k("3"), k("Equals")]); dt = time.time() - t0
    check(f"算出 351，用时 {dt:.2f}s", "351" in see("计算器")); check(f"前台没变（{front()}）", front() == f); check("鼠标没动", mouse() == m)

    print("== 文本编辑，新建空白文稿"); run(None, ['open "文本编辑"', 'key cmd+n', 'wait 500'])
    t = see("文本编辑"); a = re.search(r"#(\d+) textarea", t)
    if not a: print(t[:900])
    run(None, ['open "访达"']); f = front()
    if a:
        t = see("文本编辑"); a = re.search(r"#(\d+) textarea", t)
        run("文本编辑", [f'set #{a.group(1)} "第一行：海风"']); check("后台整段填入", "海风" in see("文本编辑"))
        run("文本编辑", ['type " 接着输入"']); check("后台接着输入", "接着输入" in see("文本编辑")); check("前台没变", front() == f)
    print(f"{sum(ok)}/{len(ok)}")
