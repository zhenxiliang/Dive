#!/usr/bin/env python3
"""用量统计：每件事的请求、token 和钱对不对。用法：usage.py [真做]
先用编的 7 天日志，和这里另算的一份逐项比；画面存到 $S/usage/，要自己看。加“真做”再在假的文件窗口里做三件事，和请求记录对账。"""
import datetime, json, os, random, shutil, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
D = os.environ.get("S", "/tmp") + "/usage"; os.makedirs(D, exist_ok=True); H = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab"); ok = []
def t(n, v, i=""): ok.append(bool(v)); print("✓" if v else "✗", n, i, flush=True)
def busy(ms):
    d = datetime.datetime.fromtimestamp(ms / 1000, datetime.timezone.utc); return d.weekday() < 5 and (1 <= d.hour < 4 or 6 <= d.hour < 10)
def cost(b): return ((b["in"] - b["hit"]) * .15 + b["hit"] * .003 + b["out"] * .6) / 1e6 * 7.1 * (2 if busy(b["t"]) else 1)
def same(a, l): return a["n"] == len(l) and a["fresh"] + a["cached"] == sum(b["in"] for b in l) and a["cached"] == sum(b["hit"] for b in l) and a["out"] == sum(b["out"] for b in l) and abs(a["yuan"] - sum(map(cost, l))) < 1e-6
def fake(f):
    """编一份日志：每天几件事，夹着判断和没做成的，另有说到一半重来的、问了一句再接着做的、被插队的、不是叫它的。"""
    R = random.Random(7); L = []; want = []; rest = []; now = time.time() * 1000
    names = ["整理桌面上的截图", "查一下明天去杭州的高铁", "把这页翻译成中文", "在备忘录里记一条买牛奶", "看看这张报销单哪里填错了", "找一款 27 寸 4K 显示器列前五个", "讲讲这道相遇问题", "往下滚一点"]
    def bill(at, why, a, b, c): x = dict(k="bill", t=int(at), why=why, model="deepseek-v4.1-flash", out=c, hit=b, est=False); x["in"] = a; L.append(x); return x
    def put(at, k, **a): L.append(dict(k=k, t=int(at), **a))
    for day in range(6, -1, -1):
        base = (datetime.datetime.now().replace(hour=15, minute=0) - datetime.timedelta(days=day)).timestamp() * 1000 if day else now - 2400000
        for i in range(R.randint(3, 6)):
            at = base + i * 300000
            for j in range(R.randint(4, 14)): rest.append(bill(at - 60000 + j * 900, "weigh", 480, 256, 1))
            name = names[(day * 3 + i) % len(names)]; put(at, "turn", goal=name); got = []
            for j in range(R.randint(1, 9)): got.append(bill(at + 1500 * (j + 1), "command", R.randint(9000, 17000), R.randint(5000, 8900), R.randint(5, 380)))
            put(at + 1500 * 10, "done", ms=1, steps=1, s=""); want.append((name, got))
    put(now - 750000, "turn", goal="还没开始就取消"); put(now - 749000, "stop")
    at = now - 600000; put(at, "turn", goal="把桌面"); a = bill(at + 300, "command", 9000, 5000, 5); put(at + 900, "turn", goal="把桌面上的截图删掉"); b = bill(at + 2000, "command", 9500, 9000, 20); put(at + 3000, "done", ms=1, steps=1, s=""); want.append(("说到一半重来", [a, b]))
    late = bill(at + 3400, "command", 9900, 9000, 9); want[-1][1].append(late)
    at = now - 500000; put(at, "turn", goal="旁边人的话"); rest.append(bill(at + 500, "command", 8000, 5000, 1)); put(at + 600, "cmd", line="ignore", r="ignore")
    at = now - 400000; put(at, "turn", goal="一直盯着这个网页"); a = bill(at + 500, "command", 9000, 8000, 9); put(at + 900, "switch", depth=1); put(at + 950, "turn", goal="先给我打开计算器"); b = bill(at + 1500, "command", 8000, 7000, 7); put(at + 2000, "done", ms=1, steps=1, s=""); put(at + 3000, "back", depth=0, away=2); put(at + 3010, "turn", goal="一直盯着这个网页"); c = bill(at + 4000, "command", 9000, 8900, 3); put(at + 5000, "stop"); want += [("被插队的", [a, c]), ("插队的", [b])]
    L.sort(key=lambda x: x["t"]); open(f, "w").write("".join(json.dumps(x, ensure_ascii=False) + "\n" for x in L)); return L, want, rest
def draw(name, **a): call({"op": "draw_settings", "page": "用量", "height": 1000, "wait": 700, "save": f"{D}/{name}.png", **a})
F = D + "/fake.jsonl"; L, want, rest = fake(F); g = call({"op": "ledger", "show": F, "span": "7 天", "names": 1}); bills = [x for x in L if x["k"] == "bill"]
t("总数一次不差", same(g["all"], bills), f"{g['all']['n']} 次，{g['all']['yuan']:.4f} 元"); t("件数对", len(g["deeds"]) == len(want), f"{len(g['deeds'])} / {len(want)}")
left = list(want); bad = []
for d in g["deeds"]:
    i = next((i for i, (_, l) in enumerate(left) if same(d, l)), None)
    if i is None: bad.append(d)
    else: left.pop(i)
t("每件事的数都对", not bad and not left, f"对不上 {bad[:2]} 剩 {[(n, len(l)) for n, l in left][:3]}"); t("听你说话单独算", same(g["rest"], rest), f"{g['rest']['n']} 次"); t("按天加起来等于总数", sum(n for _, n in g["bars"]) == len(bills) and len(g["bars"]) == 7)
draw("七天"); draw("今天", span="今天", face="Token"); draw("命中", span="30 天", face="缓存命中", order="yuan", open=max(g["deeds"], key=lambda d: d["yuan"])["id"]); draw("模型", models=True, face="请求")
if "真做" in sys.argv:
    T = os.path.expanduser(f"~/Library/Logs/Dive/test{LANE}.jsonl"); at = os.path.getsize(T); G = f"{D}/Sum{LANE}Lab"; subprocess.run(["rm", "-f", G]); shutil.copy(H + "/FileLab", G); p = subprocess.Popen([G, "200"], stderr=subprocess.DEVNULL); time.sleep(2); had = {d["id"] for d in call({"op": "ledger", "span": "今天"})["deeds"]}
    try:
        for _ in range(20):
            if call({"op": "pin", "app": f"Sum{LANE}Lab"}).get("pid") == p.pid: break
            time.sleep(.3)
        else: sys.exit("测试窗口没有钉住")
        def wait(cap=30):
            t0 = time.time(); time.sleep(1)
            while time.time() - t0 < cap and call({"op": "state"})["busy"]:
                if call({"op": "state"})["confirm"]: call({"op": "deny"})
                time.sleep(.2)
            time.sleep(1.5)
        lines = ["这里最大的文件是哪个", "把旅行照片的副本删了", "一共有几份租房合同"]
        for x in lines: call({"op": "overhear", "text": x}); wait()
        g = call({"op": "ledger", "span": "今天", "names": 1}); new = [d for d in g["deeds"] if d["id"] not in had]; r = [json.loads(x) for x in open(T, "rb").read()[at:].decode(errors="ignore").splitlines() if x[-1:] == "}"]; b = [x for x in r if x["k"] == "bill"]
        for x in b: x["hit"] = x["in"] * 3 // 4 if x["hit"] < 0 else x["hit"]
        c = [x for x in b if x["why"] == "command"]; t("真做三件，记成三件", len(new) == 3, str([(d["name"], d["n"], round(d["yuan"], 4), d["end"], round(d["ms"] / 1000, 1)) for d in new[::-1]]))
        t("和请求记录对得上", len(c) <= sum(d["n"] for d in new) <= len(b) and sum(d["fresh"] + d["cached"] + d["out"] for d in new) >= sum(x["in"] + x["out"] for x in c), f"任务里 {sum(d['n'] for d in new)} 次，记录里做事 {len(c)} 次、判断 {len(b) - len(c)} 次，共 {sum(map(cost, b)):.4f} 元")
    finally: call({"op": "stop"}); p.kill()
from PIL import Image
for n in ("七天", "今天", "命中", "模型"):
    a = Image.open(f"{D}/{n}.png").convert("RGBA"); b = Image.new("RGBA", a.size, (236, 236, 236, 255)); b.alpha_composite(a); b.convert("RGB").save(f"{D}/{n}.png")
print(f"{sum(ok)}/{len(ok)}")
