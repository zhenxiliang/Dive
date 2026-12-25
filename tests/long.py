#!/usr/bin/env python3
"""连续任务：一个 Dive、一个窗口，把很多件不同的事挨个做完，中途不重启、不换窗口。看做到后面会不会变慢、出错、把前面的混进来。
前半在一个 Safari 窗口里（真实网站，只看不动），后半在一个聊天窗口里口述消息；两段之间 Dive 也不重启。标准答案另外从网站取。
用法：long.py [网页] [消息]，不写就两段都跑。全部走“听到一句话”的路，和真人说话一样。"""
import json, os, re, shutil, subprocess, sys, time, urllib.request
sys.path.insert(0, os.path.dirname(__file__)); sys.stdout.reconfigure(errors="replace")
from ctl import call, LANE
from concurrent.futures import ThreadPoolExecutor
H = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab"); T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl"); D = os.environ.get("S", "/tmp")
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
def get(u):
    try: return urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": UA}), timeout=12).read().decode(errors="replace")
    except Exception: return ""
def js(u):
    try: return json.loads(get(u))
    except Exception: return {}
def bili():
    for _ in range(4):
        l = (js("https://api.bilibili.com/x/web-interface/ranking/v2?rid=0&type=all").get("data") or {}).get("list")
        if l: return l
        time.sleep(1.5)
    return [{}]
flat = lambda s: re.sub(r"[\s,，。、·:：!！?？\"“”'《》「」【】\[\]()（）|~\-—]", "", str(s)).lower()
osa = lambda s: subprocess.run(["osascript", "-e", f'tell application "Safari" to {s}'], capture_output=True, text=True).stdout.strip()
def truth():
    G = ["https://movie.douban.com/top250", "https://movie.douban.com/top250?start=25"]
    with ThreadPoolExecutor(8) as x:
        d = [x.submit(get, u) for u in G]; b = x.submit(bili); g = x.submit(js, "https://api.github.com/repos/ggml-org/llama.cpp"); r = x.submit(js, "https://api.github.com/repos/ggml-org/llama.cpp/releases/latest"); s = x.submit(get, "https://sspai.com"); bk = x.submit(get, "https://book.douban.com/top250"); hn = x.submit(get, "https://news.ycombinator.com"); py = x.submit(get, "https://www.python.org/downloads/")
        film = {}
        for i, h in enumerate(d):
            for k, it in enumerate(re.findall(r'<div class="item">(.*?)</li>', h.result(), re.S)):
                film[i * 25 + k + 1] = (re.search(r'class="title">([^&<]+)', it)[1], re.search(r'rating_num"[^>]*>([\d.]+)', it)[1], (re.search(r"导演: ([^\s&]+)", it) or ["", ""])[1])
        return dict(film=film, bili=b.result()[0].get("title", ""), star=g.result().get("stargazers_count", 0), rel=r.result().get("tag_name", ""), sspai=flat(s.result()), book=re.findall(r'title="([^"]+)"\s*>\s*[^<]+', bk.result())[:2], hn=[flat(t) for t in re.findall(r'class="titleline"><a[^>]*>([^<]+)', hn.result())[:6]], py=(re.search(r"Download Python ([\d.]+)", py.result()) or ["", ""])[1])
TODAY = int(subprocess.run(["date", "+%d"], capture_output=True, text=True, env={"TZ": "Asia/Shanghai"}).stdout)
def web(X):
    f = X["film"]; title = lambda n: lambda s, u: flat(f[n][0]) in flat(s) and f[n][1] in s; at = lambda p: lambda s, u: p in u
    near = lambda s: any(abs(float(m[0]) * (1000 if m[1] else 1) - X["star"]) < 1500 for m in re.findall(r"([\d.]+) ?([kK千])?", s.replace(",", "")) if m[0].strip("."))
    return [  # (怎么说, 几秒内, 怎样算对, 答案里不该有的)
     ("打开豆瓣电影 Top 250", 25, at("top250"), []),
     ("排第三的是什么电影，评分多少", 20, title(3), []),
     ("翻到下一页，看看第一部是哪部", 25, lambda s, u: flat(f[26][0]) in flat(s) and "start=25" in u, [f[3][0]]),
     ("打开B站的全站排行榜，告诉我第一名是哪个视频", 35, lambda s, u: flat(X["bili"])[:10] in flat(s) if X["bili"] else ("第一名" in s and "《" in s), [f[26][0]]),
     ("哎你中午想吃什么呀", 5, None, []),
     ("用必应搜一下北京到上海的高铁最快要多久", 35, lambda s, u: re.search(r"4 ?(个)?(小时|h|时)", s) is not None, [f[3][0], X["bili"][:8]]),
     ("北京今天天气怎么样，最高多少度", 35, lambda s, u: bool(re.search(r"\d ?(℃|°|度)", s)) and not any(int(d) != TODAY for d in re.findall(r"12 ?月 ?(\d+) ?日", s)), [f[3][0], "高铁"]),
     ("去维基百科看看长江有多长", 40, lambda s, u: re.search(r"6[,，]?[34]\d\d|6\.[34]\d?千", s) is not None, ["高铁", "天气"]),
     ("回到豆瓣那个榜单，第七名是谁导演的", 40, lambda s, u: flat(f[7][2]) in flat(s), ["长江"]),
     ("我刚才跟他说了那个事他也没回我", 5, None, []),
     ("打开少数派网站，首页最上面那篇文章叫什么", 40, lambda s, u: "sspai" in u and any(flat(x) in X["sspai"] for x in re.findall(r"[^\s，。：:《》「」“”]{6,}", s)), [f[7][0]]),
     ("看看 GitHub 上 llama.cpp 这个项目有多少 star", 40, lambda s, u: near(s), ["少数派"]),
     ("它最新发布的版本号是多少", 35, lambda s, u: bool(X["rel"]) and X["rel"].lstrip("vb") in s, []),
     ("刚才豆瓣第三名是哪部来着", 15, lambda s, u: flat(f[3][0]) in flat(s), ["llama"]),
     ("再看看豆瓣第四十一名是什么，评分多少", 40, title(41), ["llama", "长江"]),
     ("把刚才查的几样汇总给我：高铁最快多久、长江多长、llama.cpp 多少 star", 30, lambda s, u: re.search(r"4 ?(个)?(小时|h|时)", s) is not None and re.search(r"6[,，]?[34]\d\d", s) is not None and near(s), []),
     ("把B站的那个网页关掉", 25, lambda s, u: "bilibili" not in osa(f"get URL of every tab of window id {WID}"), []),
     # 从这里往下没有调过
     ("豆瓣图书 Top 250 第一名是什么书", 35, lambda s, u: flat(X["book"][0]) in flat(s), ["肖申克"]),
     ("那第二本呢", 25, lambda s, u: flat(X["book"][1]) in flat(s), []),
     ("Hacker News 现在排第一的是哪条", 35, lambda s, u: any(t[:18] in flat(s) for t in X["hn"][:3]), [X["book"][0]]),
     ("珠穆朗玛峰有多高", 30, lambda s, u: "8848" in s.replace(",", ""), ["长江"]),
     ("一美元现在能换多少人民币", 35, lambda s, u: any(6 < float(n) < 8 for n in re.findall(r"\d\.\d+", s)), ["8848"]),
     ("打开 Python 官网，看看最新版本是多少", 40, lambda s, u: bool(X["py"]) and X["py"] in s, ["v1.2.0"]),
     ("我今天让你查过哪几部电影", 25, lambda s, u: sum(f[n][0] in s for n in (3, 7, 26, 41)) >= 3, [X["book"][0]]),
     ("把豆瓣的网页都关了", 40, lambda s, u: "douban" not in osa(f"get URL of every tab of window id {WID}"), []),
    ]
C = [  # (怎么说, 发给谁, 必须有, 不能有, 几条)；数字是停几秒
 (["给小王发消息，说我今天晚点到", 1.6, "你们先吃吧", 1.6, "不用等我"], "小王", ["晚点到", "先吃", "不用等"], [], None),
 (["跟妈妈说", 1.5, "我周末回家", 1.8, "到时候给我做红烧肉"], "妈妈", ["周末回家", "红烧肉"], ["晚点到"], None),
 (["在项目群里说一下", 1.7, "今天的进度更新了", 1.5, "大家有空看一下", 1.5, "有问题直接找我"], "项目群", ["进度更新", "有空看一下", "直接找我"], ["红烧肉"], None),
 (["给小王连着发三条，第一条在吗，第二条晚上有空没，第三条一起吃饭"], "小王", ["在吗", "晚上有空没", "一起吃饭"], ["第一条", "进度"], 3),
 (["我先去倒杯水啊"], None, [], [], 0),
 (["帮我跟小王讲我不去了", 1.8, "身体有点不舒服", 1.6, "下次再约"], "小王", ["不去了", "不舒服", "下次再约"], ["晚点到", "在吗"], None),
 (["分两条发给妈妈，先说到家了，再说一切顺利"], "妈妈", ["到家了", "一切顺利"], ["红烧肉", "不舒服"], 2),
 (["给小王发我到了", 1.0, "算了先不发"], None, [], [], 0),
 (["告诉小王会议改到三点了", 1.6, "哎你把水杯递给我一下"], "小王", ["三点"], ["水杯", "我到了"], 1),
 (["给妈妈发条信息", 1.8, "明天降温多穿点", 2.2, "晚安"], "妈妈", ["降温", "晚安"], ["三点", "一切顺利"], None),
 (["回复项目群：好的，那我周三过去，记得带上合同"], "项目群", ["周三过去", "带上合同"], ["降温"], None),
 (["给小王发个你好", 4, "再发一句吃了吗"], "小王", ["你好", "吃了吗"], ["再发", "合同"], 2),
 (["给小王发他要的那个链接是 example.com", 1.6, "密码是一二三四"], "小王", ["example.com", ("一二三四", "1234")], ["吃了吗"], None),
 # 从这里往下的说法没有调过
 (["跟小王说一声", 1.5, "我十分钟后到楼下", 1.7, "让他下来接我"], "小王", ["后到楼下", "下来接我"], ["密码"], None),
 (["妈妈那边也说一下我晚点回去"], "妈妈", ["晚点回"], ["楼下"], 1),
 (["项目群里发个通知", 1.6, "下午的会取消了"], "项目群", ["会取消"], ["晚点回"], None),
 (["再补一句", 1.4, "改到明天上午十点"], "项目群", ["明天上午", ("十点", "10")], ["取消"], 1),
 (["这天也太冷了吧"], None, [], [], 0),
 (["问下小王吃饭了没有"], "小王", ["吃"], ["十点", "太冷"], 1),
 (["刚才发给妈妈的是什么来着"], "答", ["晚点回"], ["楼下"], 0),
 (["告诉妈妈我带了水果", 3, "还买了她爱吃的糕点"], "妈妈", ["水果", "糕点"], ["晚点回"], None),
 (["给小王说声谢谢"], "小王", ["谢谢"], ["水果", "吃饭"], 1),
]
def say(line, cap):
    """说一句（或几句带停顿），等它安静下来。返回这件事里的一切。"""
    at, had, t0 = os.path.getsize(T), len(call({"op": "state"})["said"]), time.time()
    for x in line if isinstance(line, list) else [line]:
        if isinstance(x, (int, float)): time.sleep(x)
        else: call({"op": "overhear", "text": x})
    t, idle, late = time.time(), 0, False
    while idle < 9:
        time.sleep(.2); st = call({"op": "state"})
        if st["confirm"]: call({"op": "deny"})
        idle = 0 if st["busy"] else idle + 1
        if time.time() - t > cap: late = True; call({"op": "stop"}); break
    rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="ignore").splitlines() if x[:1] == "{" and x[-1:] == "}"]; end = [r["t"] for r in rows if r["k"] in ("done", "stop", "cmd")]
    b, g = [r for r in rows if r["k"] == "bill"], [r for r in rows if r["k"] == "gen"]
    return dict(sec=max(0, end[-1] / 1000 - t0) if end else 0, said=" ".join(str(x) for x in st["said"][had:] + [st["summary"] if g else ""]), cmds=[r["line"] for r in rows if r["k"] == "cmd"], bad=sum(r["r"].startswith("fail") for r in rows if r["k"] == "cmd"),
                n=len(b), inn=sum(r["in"] for r in b if r["why"] == "command") / max(1, sum(r["why"] == "command" for r in b)), ttft=sum(r["ttft"] for r in g) / max(1, len(g)), late=late)
R = []
def show(part, i, line, good, r, why=""):
    R.append((part, good, r)); s = " ".join(f"({x}s)" if isinstance(x, (int, float)) else x for x in line) if isinstance(line, list) else line
    print(f"{'✓' if good else '✗'} {part}{i:>2} {r['sec']:4.0f}s {r['n']}次 每次{r['inn']/1000:.1f}k {s} → {why}" + (f" | 命令：{' / '.join(r['cmds'])[:300]}" if not good else ""), flush=True)
if __name__ == "__main__":
    want = [a for a in sys.argv[1:] if a in ("网页", "消息")] or ["网页", "消息"]; m0 = call({"op": "meter"}); call({"op": "direct", "places": ["*"]}); T0 = time.time()
    if "网页" in want:
        X = truth(); print("标准答案：", {k: (v if k not in ("film", "sspai") else {n: v[n] for n in (3, 7, 26, 41)} if k == "film" else len(v)) for k, v in X.items()}, flush=True)
        old = set(osa("get id of every window").split(", ")); subprocess.run(["open", "-g", "-a", "Safari", "https://www.bing.com"])
        for _ in range(40):
            time.sleep(.2); new = [w for w in osa("get id of every window").split(", ") if w and w not in old]
            if new: break
        else: sys.exit("没有打开新的 Safari 窗口")
        WID = new[0]; time.sleep(1.5); call({"op": "pin", "app": "Safari"})
        for i, (line, cap, ok, no) in enumerate(web(X), 1):
            r = say(line, cap); url = osa(f"get URL of current tab of window id {WID}"); mixed = [w for w in no if w and flat(w) in flat(r["said"])]
            good = (not r["cmds"]) if ok is None else not r["late"] and bool(ok(r["said"], url)) and not mixed
            show("网页", i, line, good, r, (r["said"][:130].replace("\n", " / ") or "没动") + (f"【混进了 {mixed}】" if mixed else "") + ("【超时】" if r["late"] else ""))
        print("窗口数", len(osa("get id of every window").split(", ")) - len(old - {""}), "标签页数", osa(f"count tabs of window id {WID}"), flush=True); osa(f"close window id {WID}")
    if "消息" in want:
        L, G, F = H + "/ChatLab", D + "/TelegramLab", "/tmp/dive-TelegramLab.jsonl"
        if not os.path.exists(L) or os.path.getmtime(L) < os.path.getmtime(L + ".swift"): subprocess.run(["swiftc", "-O", "-o", L, L + ".swift"], check=True, stderr=subprocess.DEVNULL)
        shutil.copy(L, G); p = subprocess.Popen([G, "1500"], stderr=subprocess.DEVNULL); time.sleep(1.4); call({"op": "pin", "app": "TelegramLab"}); k = 1
        for i, (line, to, must, no, count) in enumerate(C, 1):
            r = say(line, 26); sent = [json.loads(x) for x in open(F)][k:]; k += len(sent); txt = " ".join(x["text"] for x in sent); has = lambda w: any(z in txt for z in w) if isinstance(w, tuple) else w in txt
            num = lambda s: s.translate(str.maketrans("一二三四五六七八九", "123456789")); mine = num("".join(x for x in line if isinstance(x, str))); alien = [x["text"] for x in sent if sum(c in mine for c in num(x["text"])) < 0.6 * len(x["text"])]
            good = not alien and all((w in r["said"]) if to == "答" else has(w) for w in must) and not any(has(w) for w in no) and all(x["to"] == to for x in sent) and (bool(sent) if count is None else count == len(sent))
            show("消息", i, line, good, r, str([f"{x['to']}：{x['text']}" for x in sent]) + (" 答：" + r["said"][:80] if to == "答" else "") + ("【混进了没说过的话】" if alien else ""))
        p.kill(); p.wait()
    call({"op": "direct"}); m = call({"op": "meter"})
    for part in want:
        q = [(g, r) for a, g, r in R if a == part]; w = [r for _, r in q if r["n"] > 0 and r["cmds"]]; h = len(w) // 2; av = lambda l, k: sum(r[k] for r in l) / max(1, len(l))
        print(f"== {part} {sum(g for g, _ in q)}/{len(q)}；前半 → 后半：每件 {av(w[:h],'sec'):.0f} → {av(w[h:],'sec'):.0f}s，开口等待 {av(w[:h],'ttft'):.0f} → {av(w[h:],'ttft'):.0f}ms，每次送出 {av(w[:h],'inn')/1000:.1f}k → {av(w[h:],'inn')/1000:.1f}k，失败的命令 {sum(r['bad'] for r in w[:h])} → {sum(r['bad'] for r in w[h:])}")
    print(f"连续 {time.time() - T0:.0f} 秒，{len(R)} 件，对 {sum(g for _, g, _ in R)}；请求 {m['n'] - m0['n']} 次，{m['yuan'] - m0['yuan']:.3f} 元")
