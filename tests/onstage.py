#!/usr/bin/env python3
"""一边给别人讲、一边使唤 Dive：哪些是叫它做的，哪些是讲给别人听的。每种情形问三遍。只发文字，不动任何窗口。"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
D = "Dive 空闲，5 秒前做完：这本书现在没货，盯着这个页面，有货了叫我，结果：有货了"; I = "Dive 空闲"
H = [[4, "大家好，今天我给大家讲讲这个开源项目"]]; H2 = H + [[2, "大家看，它的星星数非常多"]]
C = [(True, s, h, c) for h, c in ((H, D), (H2, I)) for s in ("把 Star 那里圈一下", "再用箭头指一下 Issues", "圈去掉，箭头留着", "往下翻一点", "在这个标题旁边写上重点两个字", "都擦掉", "把第二段用荧光笔标出来")]
C += [(False, s, h, c) for h, c in ((H, D), (H2, I)) for s in ("大家看，它的星星数非常多", "这个项目是用 C++ 写的", "有没有同学知道这是什么意思", "我们先休息五分钟", "后面的同学能看清吗", "你把投影仪的灯关一下", "这个图画得特别清楚")]
m0 = call({"op": "meter"}); r = call({"op": "talk", "cases": [{"s": s, "heard": [[t, x] for t, x in h], "context": c} for _, s, h, c in C] * 3}, 120)["r"]; m = call({"op": "meter"})
bad = [(C[i % len(C)][0], C[i % len(C)][1]) for i, x in enumerate(r) if x["task"] != C[i % len(C)][0]]; n = len(r)
print(f"该做的做了 {sum(x['task'] for i, x in enumerate(r) if C[i % len(C)][0])}/{n // 2}，不该理的没理 {sum(not x['task'] for i, x in enumerate(r) if not C[i % len(C)][0])}/{n // 2}；错的：{sorted(set(bad))}；请求 {m['n'] - m0['n']} 次，{m['yuan'] - m0['yuan']:.4f} 元")
