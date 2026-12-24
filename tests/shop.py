#!/usr/bin/env python3
"""独立长任务：逛完 3 页 12 款显示器，参数只在详情页里，把符合条件的按价格排好，直接列给用户看（气泡）。答案由数据算出，不听模型的。"""
import html, http.server, json, os, re, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
# 名称、标价、券、分辨率、刷新率、有货
D = [("星河 U27A", 2699, 300, "4K", 60, 1), ("极光 G27Q", 1899, 100, "2K", 165, 1), ("云帆 P27K", 2199, 0, "4K", 60, 1), ("雷鸟 X32U", 3299, 500, "4K", 144, 1),
     ("晨曦 E24F", 799, 50, "1080P", 100, 1), ("远山 C27S", 2599, 200, "4K", 75, 0), ("北斗 M28U", 2399, 150, "4K", 144, 1), ("青松 L34W", 2999, 600, "带鱼屏 2K", 100, 1),
     ("白鹭 V27R", 2499, 0, "4K", 60, 1), ("赤兔 F27H", 1599, 0, "2K", 240, 1), ("玄武 S32K", 2799, 250, "4K", 60, 1), ("朱雀 D27U", 1999, 80, "4K", 60, 1)]
ANS = sorted([(p - c, n) for n, p, c, r, hz, ok in D if r == "4K" and ok and p - c < 2500])
seen = set(); hits = []
CSS = "<style>body{font:17px system-ui;max-width:820px;margin:30px auto}.i{border:1px solid #ddd;padding:14px;margin:10px 0;display:flex;justify-content:space-between}a{color:#06c}td{padding:6px 18px 6px 0}</style>"
class S(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        m = re.match(r"/shop(?:\?p=(\d))?$", self.path); d = re.match(r"/item/(\d+)$", self.path)
        if m:
            p = int(m[1] or 1); b = f"<title>显示器专场 第 {p} 页</title><h1>显示器专场</h1><p>共 12 款，第 {p}/3 页</p>"
            for i in range((p - 1) * 4, p * 4): b += f'<div class=i><b>{D[i][0]}</b><span>标价 {D[i][1]} 元 <a href="/item/{i}">详情</a></span></div>'
            b += " ".join(f'<a href="/shop?p={q}">第 {q} 页</a>' for q in (1, 2, 3) if q != p)
        elif d and int(d[1]) < 12:
            i = int(d[1]); seen.add(i); hits.append(i); n, p, c, r, hz, ok = D[i]
            b = f"<title>{n}</title><h1>{n}</h1><table><tr><td>标价<td>{p} 元<tr><td>优惠券<td>{'立减 %d 元' % c if c else '无'}<tr><td>分辨率<td>{r}<tr><td>刷新率<td>{hz}Hz<tr><td>库存<td>{'有货' if ok else '缺货'}</table><p><a href='/shop?p={i//4+1}'>返回列表</a></p>"
        else: self.send_response(404); self.end_headers(); return
        b = ("<!doctype html><meta charset=utf8>" + CSS + b).encode(); self.send_response(200); self.send_header("Cache-Control", "no-store"); self.send_header("Content-Type", "text/html; charset=utf-8"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
if __name__ == "__main__":
    s = http.server.ThreadingHTTPServer(("127.0.0.1", 18081), S); threading.Thread(target=s.serve_forever, daemon=True).start()
    subprocess.run(["open", "-g", "-a", "Safari", "http://127.0.0.1:18081/shop"]); time.sleep(1.2)
    print(call({"op": "script", "app": "Safari", "lines": ["place center 2", "front"]})["r"])
    goal = "把这个显示器专场 3 页 12 款的详情都看一遍，挑出 4K、有货、用券后低于 2500 元的，按券后价从低到高列给我看"
    at = os.path.getsize(T)
    def rows_since():
        with open(T) as f: f.seek(at); return [json.loads(l) for l in f]
    print(call({"op": "run", "app": "Safari", "text": goal})); t = time.time()
    if "resume" in sys.argv:
        # 做到一半把程序杀掉重开，再说一句“继续刚才的任务”
        time.sleep(11); print("中断前看过", len(seen), "款"); half = set(seen); hits.clear(); subprocess.run([os.path.dirname(os.path.abspath(__file__)) + "/restart.sh"]); seen.clear()
        print(call({"op": "run", "app": "Safari", "text": "继续刚才的任务"}))
    if "noise" in sys.argv:
        # 做事途中听到不相干的话，任务不能断
        for wait, say in ((3, "值得学习的食品"), (3, "鸡馍。")):
            time.sleep(wait); print("插话:", say, "| 当时看过", len(seen), "款"); call({"op": "overhear", "text": say})
    if "nudge" in sys.argv:
        # 做到一半停下，再追问一句，要接着原来的任务做
        time.sleep(6); call({"op": "stop"}); print("停下时看过", len(seen), "款"); time.sleep(1)
        call({"op": "run", "app": "Safari", "text": "哦，你怎么没有继续进行呢"})
    while time.time() - t < 400:
        time.sleep(1); st = call({"op": "state"})
        if st["confirm"]: print("要确认:", st["confirm"]); call({"op": "deny"})
        if not st["busy"]: break
    else: call({"op": "stop"})
    el = time.time() - t; body = (call({"op": "state"})["said"] or [""])[-1]
    opened = [r["line"] for r in rows_since() if r["k"] == "cmd" and r["line"].startswith("open")]; listed = "\n".join(l for l in body.split("\n") if re.match(r"\s*\d+[.、．]", l)) or "\n".join(body.split("\n")[1:]); extra = [l for l in body.split("\n")[1:] if l not in listed]
    pos = [listed.find(n.split()[1]) for _, n in ANS]
    wrong = [n for n, *_ in D if n not in [x for _, x in ANS] and n.split()[1] in listed]
    ok = all(p >= 0 for p in pos) and pos == sorted(pos) and all(str(p) in listed for p, _ in ANS) and not wrong
    rows = rows_since()
    g = [r for r in rows if r["k"] == "gen"]; miss = sum(r["in"] - r["hit"] for r in g); hit = sum(r["hit"] for r in g); out = sum(r["out"] for r in g)
    print("标准答案:", ANS); print("气泡内容:", body[:1200].replace("\n", " / ")); print("打开过别的应用:", opened); print("多列了:", wrong, "| 附加说明:", extra, "| 看过详情", len(seen), "/12")
    if "resume" in sys.argv: print("重开后又看了", len(seen), "款，其中重复", len(set(hits) & half))
    print("✓ 完全正确" if ok else "✗ 不正确", f"用时 {el:.0f}s，{len(g)} 轮，费用约 ${(miss*.3+hit*.006+out*1.2)/1e6:.4f}"); print("它的交代:", call({"op": "state"})["summary"])
    for r in rows:
        if r["k"] in ("plan", "check", "confirm"): print("  ", r["k"], (r.get("steps") or r.get("v") or str(r))[:300])
        if r["k"] == "cmd" and r["line"].split()[0] in ("note", "tick"): print("     ", r["line"][:120])
