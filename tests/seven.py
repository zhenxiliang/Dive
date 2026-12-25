#!/usr/bin/env python3
"""日常的另外七件事，一个 Dive 连着做，中途不重启：读长文、讲题、挑错、搬信息、盯着、演示、译文贴在原文旁。
真实网站只看不动；填表和搬信息用假窗口。每件存一张主人看到的样子到 $S/seven/，要自己看图。用法：seven.py [读] [讲] [错] [搬] [盯] [演] [译]"""
import json, os, re, shutil, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__)); sys.stdout.reconfigure(errors="replace")
from ctl import call, LANE
from long import say
D = os.environ.get("S", "/tmp") + "/seven" + LANE; os.makedirs(D, exist_ok=True); H = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab"); T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl")
st = lambda: call({"op": "state"}); places = lambda: call({"op": "ink"})["places"]; han = lambda s: re.search(r"[\u4e00-\u9fff]", s) is not None
R = []; N = [0]; live = []
def rows(at): return [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="ignore").splitlines() if x[:1] == "{" and x[-1:] == "}"]
def app(lab, name, *a, pipe=False):
    """每个窗口一份自己的程序，名字不同，免得认错。"""
    L, G = f"{H}/{lab}", f"{D}/{name}{LANE}Lab"
    if not os.path.exists(L) or os.path.getmtime(L) < os.path.getmtime(L + ".swift"): subprocess.run(["swiftc", "-O", "-o", L, L + ".swift"], check=True, stderr=subprocess.DEVNULL)
    subprocess.run(["rm", "-f", G]); shutil.copy(L, G); p = subprocess.Popen([G, *map(str, a)], stdin=subprocess.PIPE if pipe else None, stdout=subprocess.PIPE if pipe else subprocess.DEVNULL, stderr=subprocess.DEVNULL, text=True); live.append(p); time.sleep(1.5 if not pipe else 4); return p, f"{name}{LANE}Lab"
def pin(name, pid, *others):
    for _ in range(20):
        if call({"op": "pin", "app": name, "besides": list(others)}).get("pid") == pid: return
        time.sleep(.3)
    sys.exit("测试窗口没有钉住，停下")
class Web:
    def __init__(self, url, name="Page"): self.p, self.name = app("WebLab", name, url, 1500, pipe=True)
    def do(self, x): self.p.stdin.write(x.replace("\n", " ") + "\n"); self.p.stdin.flush(); return self.p.stdout.readline().strip()
    def go(self, u): self.do("go " + u); time.sleep(5)
    def text(self): return self.do("js document.body.innerText")
def shot(on, name): call({"op": "ink", "save": f"{D}/{name}.jpg", **({"app": on} if on else {"on": "light"})})
def show(kind, line, good, r, why): R.append((kind, bool(good))); print(f"{'✓' if good else '✗'} {kind} {r['sec']:4.0f}s {r['n']}次 {line} → {why}" + ("【超时】" if r["late"] else "") + ("" if good else " | " + " / ".join(r["cmds"])[:420]), flush=True)
def do(kind, line, cap, on, ok, note=lambda r: ""):
    N[0] += 1; r = say(line, cap); time.sleep(.3); P = places(); shot(on, f"{kind}{N[0]:02}"); show(kind, line, not r["late"] and ok(r, P), r, f"{note(r)} 画着 {len(P)} 笔；说：{r['said'][:170]}"); return r, P
def crop(name):
    o = call({"op": "observe", "app": name}); return [float(x) for x in re.findall(r"-?[\d.]+", o["crop"])], o["text"]
def boxes(name):
    """控件：编号、名字、中心在屏幕上的位置。"""
    c, t = crop(name); return [(m[2], c[0] + int(m[3]) / 1000 * c[2], c[1] + int(m[4]) / 1000 * c[3]) for m in re.finditer(r"#(\d+) (.*?)@(\d+),(\d+)", t)]
def ringed(name, *labels, wide=None):
    """这几个名字的控件，哪些被圈住或划到了。"""
    P = [p["at"] for p in places() if not p["text"]]; out = []
    for l in labels:
        if any(re.search(l, n) and any(y - 16 <= Y <= y + h + 16 and 14 < h < 160 and (x - 22 <= X <= x + w + 22 and (wide is None or w > wide) or wide is not None and x < X and X - 260 < x and x + w > X - wide) for x, y, w, h in P) for n, X, Y in boxes(name)): out.append(l)
    return out
def read(web):
    web.go("https://zh.wikipedia.org/zh-cn/Kindle"); body = web.text(); money = [y.strip() for y in re.split(r"[。；]", body) if re.search(r"\d ?(美元|美金|人民币|日元|英镑|欧元)|售价|定价", y) and len(y) < 400]
    print(f"   （这篇约 {len(body)} 字，跟钱有关约 {len(money)} 句）", flush=True); pin(web.name, web.p.pid)
    do("读", "这篇文章讲了什么，三句话告诉我", 25, web.name, lambda r, P: len(r["said"]) > 30 and "Kindle" in r["said"])
    do("读", "把这篇里跟价格有关的句子都标出来", 90, web.name, lambda r, P: any("<mark" in c for c in r["cmds"]) and len(P) >= 3, lambda r: f"写了 {sum('<mark' in c for c in r['cmds'])} 处标记")
    # 滚到别处，看划线跟不跟得住字。
    for i, y in enumerate((1500, 3000, 5200)): web.do(f"js scrollTo(0,{y})"); time.sleep(1.2); shot(web.name, f"读滚动{i + 1}")
    web.do("js scrollTo(0,0)")
    do("读", "它第一代是哪年出的，卖多少钱", 40, web.name, lambda r, P: "2007" in r["said"] and "399" in r["said"])
    do("读", "把标的都去掉", 10, web.name, lambda r, P: not P)
def teach(web):
    pin(web.name, web.p.pid)
    w = lambda P: " ".join(p["text"] for p in P)
    do("讲", "甲乙两地相距四百八十公里，快车每小时九十，慢车每小时七十，同时相向开出，几小时相遇，画图讲给我听", 50, None, lambda r, P: len(P) >= 6 and re.search(r"3 ?(个)?小时|三(个)?小时", w(P) + r["said"]))
    do("讲", "还是没懂，为什么要把两个速度加起来", 50, None, lambda r, P: "160" in w(P) + r["said"])
    do("讲", "换一道，鸡兔同笼，头三十五个，脚九十四只，我不会，画图讲讲", 60, None, lambda r, P: len(P) >= 5 and re.search(r"23", w(P) + r["said"]) and re.search(r"12", w(P) + r["said"]) and "公里" not in w(P))
    do("讲", "光合作用是怎么回事，画个图讲给我听", 60, None, lambda r, P: len(P) >= 8 and all(x in w(P) + r["said"] for x in ("氧", "二氧化碳", "水")) and "鸡" not in w(P))
    do("讲", "擦掉", 8, None, lambda r, P: not P)
def wrong():
    p, n = app("DeskLab", "Form", "form", 600); pin(n, p.pid); bad = ("手机号", "出差(结束|开始)", "合计")
    do("错", "看看这张报销单哪里填错了，圈出来", 45, n, lambda r, P: len(ringed(n, *bad, wide=200)) == 3 and not ringed(n, "姓名", "邮箱", "交通费"), lambda r: f"圈对 {ringed(n, *bad, wide=200)}，多圈 {ringed(n, '姓名', '邮箱', '交通费', '餐饮费', '住宿费')}")
    do("错", "合计应该填多少", 20, n, lambda r, P: "500" in r["said"])
    do("错", "知道了，圈都去掉吧", 12, n, lambda r, P: not P); p.kill(); p.wait()
def carry(web):
    web.go("https://www.w3.org/contact/"); mail = sorted(set(x.lower() for x in re.findall(r"[\w.+-]+@[\w-]+\.[\w.]*\w", web.text()))); print("   （页面上的邮箱：", mail, "）", flush=True)
    p, n = app("DeskLab", "Table", "table", 900); f = f"/tmp/dive-{n}.jsonl"; table = lambda: ([x["rows"] for x in map(json.loads, open(f)) if "rows" in x] or [[]])[-1]
    pin(web.name, web.p.pid, n)
    def ok(r, P): t = table(); got = [c[1].lower() for c in t]; return mail and sorted(set(got)) == mail and all(c[0] for c in t)
    do("搬", "把这个网页上的联系邮箱都整理到联系表里，第一列写用途，第二列写邮箱", 120, n, ok, lambda r: f"表里 {len(table())} 行：{table()[:3]}…")
    do("搬", "备注那一列都写上 W3C", 60, n, lambda r, P: table() and all("W3C" in c[2] for c in table()), lambda r: f"备注 {[c[2] for c in table()]}")
    p.kill(); p.wait(); pin(web.name, web.p.pid)
def watch(web):
    """盯着的时候花多少、晚多久、中间问一句答不答得上、插一件别的事以后还盯不盯。"""
    p, n = app("DeskLab", "Down", "down", 400, 60); pin(n, p.pid); t0 = time.time(); m0 = call({"op": "meter"}); at = os.path.getsize(T); call({"op": "overhear", "text": "下载完了告诉我"}); time.sleep(22)
    then = (time.time() - t0) / 60 * 812; m1 = call({"op": "meter"}); had = len(st()["said"]); call({"op": "overhear", "text": "现在下到多少了"}); time.sleep(8); mid = " ".join(st()["said"][had:]); told = [float(x) for x in re.findall(r"(\d+) ?MB", mid)]; early = "完成" in mid and "没" not in mid and "还" not in mid or not any(abs(x - then) < 90 for x in told)
    end = 0
    while time.time() - t0 < 110:
        x = [json.loads(l) for l in open(f"/tmp/dive-{n}.jsonl")]; end = next((q["done"] for q in x if "done" in q), end); s = st()
        if end and (not s["busy"] or any(re.search("下(载)?(好|完)", str(q)) for q in s["said"][had:])): break
        if not s["busy"] and not end: break
        time.sleep(.3)
    late = time.time() - end if end else -1; time.sleep(1); s = st(); m = call({"op": "meter"}); c = [x["line"] for x in rows(at) if x["k"] == "cmd"]
    show("盯", "下载完了告诉我（60 秒下完，中间问一句）", end and 0 <= late < 8 and re.search(r"\d", mid) and not early, dict(sec=time.time() - t0, n=m["n"] - m0["n"], late=False, cmds=c), f"下完后 {late:.1f} 秒告诉的；头 22 秒发了 {m1['n'] - m0['n']} 次，一共 {m['yuan'] - m0['yuan']:.4f} 元；问进度答：{mid[:50]}（那时应该是 {then:.0f} MB 上下）；最后说：{(s['said'][-1:] or [''])[0][:60]}")
    call({"op": "stop"}); p.kill(); p.wait()
    # 网页自己不会变，要刷新才看得到有没有货。
    web.go("https://books.toscrape.com/catalogue/a-light-in-the-attic_1000/index.html"); web.do("rule document.querySelectorAll('.availability').forEach(e=>{e.textContent='Out of stock 暂时缺货'}); document.querySelectorAll('td').forEach(e=>{if(/In stock/.test(e.textContent))e.textContent='Out of stock'})"); web.do("js location.reload()"); time.sleep(3)
    pin(web.name, web.p.pid); t0 = time.time(); m0 = call({"op": "meter"}); at = os.path.getsize(T); call({"op": "overhear", "text": "这本书现在没货，盯着这个页面，有货了叫我"}); time.sleep(40); early = not st()["busy"]; web.do("rule off"); back = time.time()
    while time.time() - back < 60 and st()["busy"]: time.sleep(.3)
    s = st(); m = call({"op": "meter"}); c = [x["line"] for x in rows(at) if x["k"] == "cmd"]
    show("盯", "这本书现在没货，盯着这个页面，有货了叫我（40 秒后有货，要刷新才看得到）", not early and not s["busy"], dict(sec=time.time() - t0, n=m["n"] - m0["n"], late=s["busy"], cmds=c), f"有货后 {time.time() - back:.0f} 秒告诉的，一共 {m['yuan'] - m0['yuan']:.4f} 元；说：{(s['said'][-1:] or [''])[0][:70]}"); call({"op": "stop"})
def present(web):
    web.go("https://github.com/ggml-org/llama.cpp"); pin(web.name, web.p.pid); n = web.name
    do("演", "大家好，今天我给大家讲讲这个开源项目", 6, n, lambda r, P: not P and not r["cmds"])
    do("演", "把 Star 那里圈一下", 15, n, lambda r, P: ringed(n, r"\bStar") != [], lambda r: "")
    do("演", "大家看，它的星星数非常多", 6, n, lambda r, P: len(P) >= 1 and not any(c.startswith(("click", "clear")) for c in r["cmds"]))
    do("演", "再用箭头指一下 Issues", 15, n, lambda r, P: "箭头" in " ".join(p["name"] for p in P) or len(P) >= 2)
    do("演", "圈去掉，箭头留着", 12, n, lambda r, P: ringed(n, r"\bStar") == [] and len(P) >= 1)
    do("演", "在屏幕中间写个大标题，本地大模型", 20, n, lambda r, P: any("本地大模型" in p["text"] for p in P))
    do("演", "好，这一页讲完了，都擦掉", 10, n, lambda r, P: not P)
def translate(web):
    web.go("https://www.python.org/"); pin(web.name, web.p.pid); n = web.name; want = {"About": "关于", "Downloads": "下载", "Documentation": "文档", "Community": "社区", "Success Stories": "案例|故事", "News": "新闻", "Events": "活动"}
    def near():
        P, B = places(), boxes(n); return [k for k, v in want.items() if any(re.search(rf"\b{k}\b", b[0]) and any(re.search(v, p["text"]) and abs(p["at"][0] + p["at"][2] / 2 - b[1]) < 90 and abs(p["at"][1] + p["at"][3] / 2 - b[2]) < 70 for p in P) for b in B)]
    do("译", "把上面那排菜单翻译成中文，标在原文旁边", 35, n, lambda r, P: len(near()) >= 6, lambda r: f"标在旁边的 {near()}")
    do("译", "收起来", 8, n, lambda r, P: not P)
    web.go("https://en.wikipedia.org/wiki/Pelican")
    do("译", "把正文第一段翻译成中文，贴在它旁边", 45, n, lambda r, P: sum(len(p["text"]) for p in P if han(p["text"])) >= 40, lambda r: "贴了：" + " ".join(p["text"] for p in places() if han(p["text"]))[:120])
    do("译", "清掉", 8, n, lambda r, P: not P)
if __name__ == "__main__":
    want = [a for a in sys.argv[1:] if a in "读讲错搬盯演译"] or list("读讲错搬盯演译"); m0 = call({"op": "meter"}); T0 = time.time(); call({"op": "direct"}); web = Web("https://example.com")
    try:
        for k in want: {"读": lambda: read(web), "讲": lambda: teach(web), "错": wrong, "搬": lambda: carry(web), "盯": lambda: watch(web), "演": lambda: present(web), "译": lambda: translate(web)}[k]()
    finally:
        call({"op": "stop"})
        for p in live: p.kill()
    m = call({"op": "meter"}); print("｜".join(f"{k} {sum(g for q, g in R if q == k)}/{sum(q == k for q, _ in R)}" for k in dict.fromkeys(q for q, _ in R)) + f"；{time.time() - T0:.0f} 秒；请求 {m['n'] - m0['n']} 次，{m['yuan'] - m0['yuan']:.3f} 元")
