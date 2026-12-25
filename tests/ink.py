#!/usr/bin/env python3
"""在屏幕上画：一个 Dive、一个 Safari 窗口，画图、标注、改、擦、放大字，和普通的事混在一起挨个做完，中途不重启。
每件做完存一张“主人看到的样子”到 $S/ink/，要自己看图。用法：ink.py [新] [只做前几件]。真实网站，只看不动。"""
import json, os, re, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
from long import say, osa
D = os.environ.get("S", "/tmp") + "/ink"; os.makedirs(D, exist_ok=True)
def inside():
    """标注里有几笔真的落在窗口里：说画了不算，看得见才算。"""
    b = [int(x) for x in osa(f"get bounds of window id {WID}").split(", ")]
    return [p["name"] + p["text"] for p in call({"op": "ink"})["places"] if b[0] <= p["at"][0] + p["at"][2] / 2 <= b[2] and b[1] <= p["at"][1] + p["at"][3] / 2 <= b[3]]
def around(*labels):
    """每个名字对应的控件，是不是都有一个圈正好圈着它（圈的中心离控件中心不到 40 个点）。"""
    o = call({"op": "observe", "app": "Safari"}); c = [float(x) for x in re.findall(r"-?[\d.]+", o["crop"])]; P = [(p["at"][0] + p["at"][2] / 2, p["at"][1] + p["at"][3] / 2) for p in call({"op": "ink"})["places"] if not p["text"] and "箭头" not in p["name"]]
    for w in labels:
        q = [(c[0] + int(x) / 1000 * c[2], c[1] + int(y) / 1000 * c[3]) for l in o["text"].split("\n") if re.search(w, l) for x, y in re.findall(r"@(\d+),(\d+)", l)[:1]]
        if not any(((x - X) ** 2 + (y - Y) ** 2) ** .5 < 40 for x, y in P for X, Y in q): return False
    return True
names = lambda: " ".join(p["name"] + p["text"] for p in call({"op": "ink"})["places"])
said = lambda: call({"op": "ink"})["said"]; strokes = lambda s: sum(int(n) for n in re.findall(r"(\d+) 笔", s)); size = lambda: call({"op": "ink"})["letters"]
PAGE = "https://zh.wikipedia.org/wiki/鹈鹕"
# (怎么说, 几秒内, 底图：screen 空桌面 / page 窗口, 怎样算对 (画着的, 之前画着的, 说的话, 命令))
T = [
 ("画一只骑自行车的鹈鹕", 40, "screen", lambda a, b, s, c: strokes(a) >= 8 and "屏幕正中" in a),
 ("给它戴一顶红色的帽子", 30, "screen", lambda a, b, s, c: strokes(a) > strokes(b)),
 ("帽子换成蓝色的吧", 30, "screen", lambda a, b, s, c: strokes(b) * .8 <= strokes(a) <= strokes(b) + 3),
 ("擦掉", 8, "screen", lambda a, b, s, c: a == ""),
 ("这个页面的搜索框在哪，圈给我看", 25, "page", lambda a, b, s, c: len(inside()) >= 1),
 ("再用箭头指一下切换语言的地方", 25, "page", lambda a, b, s, c: len(inside()) > strokes(b)),
 ("往下滚一点", 8, "page", lambda a, b, s, c: a == b),
 ("你晚上几点回来呀", 5, "page", lambda a, b, s, c: a == b),
 ("这一页讲的鹈鹕一共有几种", 30, "page", lambda a, b, s, c: "8" in s or "八" in s),
 ("把正文第一句话用红线划出来", 30, "page", lambda a, b, s, c: any("<mark" in x for x in c) and len(inside()) >= 2),
 ("只留下红线，别的标注去掉", 20, "page", lambda a, b, s, c: 2 <= len(inside()) and "搜索框" not in a and "切换语言" not in a),
 ("在照片里指出鹈鹕的嘴，写上大嘴", 25, "page", lambda a, b, s, c: any("大嘴" in x for x in inside())),
 ("不用再画了，都擦掉", 10, "page", lambda a, b, s, c: a == ""),
 ("画个图给我讲讲 TCP 三次握手", 45, "screen", lambda a, b, s, c: strokes(a) >= 8),
 ("字太小了，看不清", 40, "screen", lambda a, b, s, c: "SYN" in a and strokes(a) < strokes(b) * 1.5),
 ("换一张，画柱状图：一月 30，二月 45，三月 28，四月 60", 40, "screen", lambda a, b, s, c: all(x in names() for x in ("一月", "四月")) and "SYN" not in names()),
 ("清屏", 8, "screen", lambda a, b, s, c: a == ""),
 ("在屏幕上用大字写：开会中，请勿打扰", 25, "screen", lambda a, b, s, c: "开会中" in a),
 ("去掉请勿打扰，改成半小时后回来", 25, "screen", lambda a, b, s, c: "半小时后回来" in a and "勿打扰" not in a),
 ("收起来吧", 10, "screen", lambda a, b, s, c: a == ""),
]
# 没有调过的一组，换一个网站
N = [
 ("我想给这个项目点个星，点哪里，画出来", 25, "page", lambda a, b, s, c: around(r"\bStar\b") and not any(x.startswith("click") for x in c)),
 ("把 Issues 和 Pull requests 两个标签圈出来", 25, "page", lambda a, b, s, c: around("Issues", "Pull requests")),
 ("擦了吧", 8, "page", lambda a, b, s, c: a == ""),
 ("画一张太阳、地球、月亮的关系图", 40, "screen", lambda a, b, s, c: strokes(a) >= 5 and all(x in a for x in ("太阳", "地球", "月亮"))),
 ("月亮画大一点", 25, "screen", lambda a, b, s, c: abs(strokes(a) - strokes(b)) <= 3),
 ("把太阳去掉", 20, "screen", lambda a, b, s, c: 0 < strokes(a) < strokes(b)),
 ("这个项目有多少颗星", 25, "page", lambda a, b, s, c: re.search(r"\d", s) is not None),
 ("在页面上把那个数字圈出来", 25, "page", lambda a, b, s, c: len(inside()) >= 1),
 ("用荧光笔把右边那句项目简介标出来", 25, "page", lambda a, b, s, c: strokes(a) > 0 and any("mark" in x for x in c)),
 ("清掉", 8, "page", lambda a, b, s, c: a == ""),
 ("画一个周一到周五的课程表，周三下午写上体育课", 45, "screen", lambda a, b, s, c: "体育课" in names()),
 ("体育课三个字改成红色", 25, "screen", lambda a, b, s, c: abs(strokes(a) - strokes(b)) <= 2),
 ("再画个饼图，房租三千、吃饭两千、交通五百、其他一千五", 30, "screen", lambda a, b, s, c: all(x in names() for x in ("房租", "交通")) and "课表" not in names()),
 ("换成折线图：周一到周五气温 3、5、8、6、2 度", 30, "screen", lambda a, b, s, c: all(x in names() for x in ("周一", "周五")) and "房租" not in names() and len({round(p["at"][0]) for p in call({"op": "ink"})["places"] if p["text"] in "35862"}) >= 5),
 ("我去吃个饭啊", 5, "screen", lambda a, b, s, c: a == b),
 ("把画的都收起来", 12, "screen", lambda a, b, s, c: a == ""),
]
if __name__ == "__main__":
    if "新" in sys.argv: T, PAGE = N, "https://github.com/ggml-org/llama.cpp"
    n = next((int(a) for a in sys.argv[1:] if a.isdigit()), len(T)); P = "n" if T is N else ""; m0 = call({"op": "meter"}); T0 = time.time(); ok = 0
    old = set(osa("get id of every window").split(", ")); subprocess.run(["open", "-g", "-a", "Safari", PAGE])
    for _ in range(40):
        time.sleep(.2); new = [w for w in osa("get id of every window").split(", ") if w and w not in old]
        if new: break
    else: sys.exit("没有打开新的 Safari 窗口")
    WID = new[0]; time.sleep(2.5); call({"op": "pin", "app": "Safari"})
    try:
        for i, (line, cap, on, good) in enumerate(T[:n], 1):
            b = said(); r = say(line, cap); a = said(); g = bool(good(a, b, r["said"], r["cmds"])) and not r["late"]; ok += g
            f = f"{D}/{P}{i:02}.jpg"; call({"op": "ink", "save": f, **({"app": "Safari"} if on == "page" else {"on": "light" if i % 2 else "dark"})})
            print(f"{'✓' if g else '✗'} {i:>2} {r['sec']:4.0f}s {r['n']}次 {line} → {a[:110] or '没有画'}" + (f" | 说：{r['said'][:90]}" if r["said"].strip() else "") + ("【超时】" if r["late"] else "") + ("" if g else " | " + " / ".join(r["cmds"])[:260]), flush=True)
    finally: osa(f"close window id {new[0]}"); call({"op": "stop"})
    m = call({"op": "meter"}); print(f"{ok}/{min(n, len(T))}，{time.time() - T0:.0f} 秒；请求 {m['n'] - m0['n']} 次，{m['yuan'] - m0['yuan']:.3f} 元")
