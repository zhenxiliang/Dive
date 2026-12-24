#!/usr/bin/env python3
"""哪种改法真的更快：图片大小、有没有图、走不走代理、要不要先写局势。交替着测，避免服务器忙闲不均。"""
import http.server, os, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, show
from ctl import call
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
show("http://127.0.0.1:18080/garden2.html?scene=4"); time.sleep(.5)
base = "用户说：玩这个游戏，直到胜利或失败\n[长任务] 已进行 40 秒，第 30 轮\n[格子] 草地 5 行 9 列\n[当前目标] 用豌豆射手 → 第2行第3列\n[截图] 目标窗口\n第%d次。"
A = base + "先写一行 see，再写现在就能成功的命令。"; B = base + "只写一条现在就能成功的命令，不写 see。"
C = {"现在的做法": dict(text=A), "开着思考": dict(text=A, think=True), "直连": dict(text=A, direct=True), "直连+120万像素": dict(text=A, direct=True, px=1.2e6), "再加不写局势": dict(text=B, direct=True, px=1.2e6)} if "now" in sys.argv else {"现在的做法": dict(text=A), "图缩到 80 万像素": dict(text=A, px=8e5), "图缩到 40 万像素": dict(text=A, px=4e5), "不带图": dict(text=A, blind=True), "不经代理直连": dict(text=A, direct=True), "不写局势": dict(text=B)}
R = {k: [] for k in C}; n = next((int(a) for a in sys.argv[1:] if a.isdigit()), 7)
for i in range(n):
    for k, o in C.items():
        r = call({"op": "ask", "app": "Safari", "real": True, **{**o, "text": o["text"] % (i * 10 + len(k))}})
        if "error" in r: print(k, r["error"]); continue
        R[k].append(r)
m = lambda v: sorted(v)[len(v) // 2]
for k, v in R.items():
    if v: print(f"{k:<12}\t首字 {m([x['ttft'] for x in v]):4d}  首条 {m([x['line'] for x in v]):4d}  说完 {m([x['ms'] for x in v]):4d} ms\t输入 {m([x['in'] for x in v])}（缓存 {m([x['hit'] for x in v])}） 输出 {m([x['out'] for x in v])}  图 {m([x['kb'] for x in v])}KB  n={len(v)}")
