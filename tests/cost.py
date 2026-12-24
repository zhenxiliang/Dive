#!/usr/bin/env python3
"""DeepSeek 花费。先 cost.py mark，测完 cost.py 报这段时间的次数、用量和金额；cost.py live 看正在用的那份今天花了多少；cost.py since "2026-12-23 04:10" 把所有并排的测试实例从那时起的花费加在一起。"""
import datetime, glob, json, os, sys
L = os.path.expanduser("~/Library/Logs/Dive/"); M = "/tmp/dive-cost-mark"; live = "live" in sys.argv; F = L + ("trace.jsonl" if live else "test.jsonl")
if "mark" in sys.argv: open(M, "w").write(str(os.path.getsize(F))); sys.exit()
at = 0 if live else min(int(open(M).read()) if os.path.exists(M) else 0, os.path.getsize(F))
rows = [json.loads(l) for l in open(F, "rb").read()[at:].decode(errors="ignore").splitlines() if l.startswith("{")]
b = [r for r in rows if r["k"] == "bill"]
if live: d = datetime.date.today(); b = [r for r in b if datetime.date.fromtimestamp(r["t"] / 1000) == d]
if "since" in sys.argv:
    t0 = datetime.datetime.strptime(sys.argv[-1], "%Y-%m-%d %H:%M").timestamp() * 1000
    b = [r for f in glob.glob(L + "test*.jsonl") for r in (json.loads(l) for l in open(f, errors="ignore") if '"k":"bill"' in l and l.startswith("{")) if r["t"] >= t0]
real = [r for r in b if not r["est"]]; rate = sum(r["hit"] for r in real) / max(1, sum(r["in"] for r in real))
def peak(ms):
    u = datetime.datetime.fromtimestamp(ms / 1000, datetime.timezone.utc); return u.weekday() < 5 and (1 <= u.hour < 4 or 6 <= u.hour < 10)
usd = 0; tin = hit = out = 0
for r in b:
    h = r["in"] * rate if r["est"] else r["hit"]; k = 2 if peak(r["t"]) else 1
    usd += k * ((r["in"] - h) * .15 + h * .003 + r["out"] * .6) / 1e6; tin += r["in"]; hit += h; out += r["out"]
p = sum(peak(r["t"]) for r in b)
print(f"DeepSeek 花费（估算）：请求 {len(b)} 次（其中中途取消 {len(b)-len(real)} 次）；输入 {tin/1e4:.1f} 万（缓存命中 {hit/max(1,tin)*100:.0f}%），输出 {out/1e4:.2f} 万；约 ${usd:.4f}，合人民币约 {usd*7.1:.2f} 元" + (f"；{p} 次在高峰价时段" if p else ""))
