#!/usr/bin/env python3
"""大脑写的小段代码：算得对、算得快、停得下来、出不去。不用模型。"""
import os, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
ok = n = 0
def run(c, s=6): t = time.time(); r = call({"op": "js", "code": c, "seconds": s}); return r, time.time() - t
def check(name, good, r): global ok, n; n += 1; ok += bool(good); print("✓" if good else "✗", name, "" if good else r)
r, _ = run("print([1,2,3].map(x=>x*2))"); check("能算", r["text"] == "[2,4,6]", r)
r, t = run("let k=0;for(let i=0;i<3e8;i++)k=(k+i)&1023;print(k)"); check(f"三亿次循环 {t:.1f} 秒", r["ok"] and t < 5, r)
r, _ = run("for(const x of [1,2])act(`click ${x}00 300`);print('好')"); check("能下指令", r["acts"] == ["click 100 300", "click 200 300"] and r["text"] == "好", r)
r, t = run("while(true){}", 1); check(f"死循环 {t:.1f} 秒停下", not r["ok"] and t < 2, r)
r, _ = run("print(1+1)"); check("停下之后还能再算", r["text"] == "2", r)
for c in ("fetch('https://example.com')", "new XMLHttpRequest()", "new WebSocket('ws://a.b')", "new Worker('a.js')", "require('fs')", "new RTCPeerConnection()"): r, _ = run(c, 2); check(f"出不去：{c}", not r["ok"], r)
r, _ = run("location='https://example.com';print(1)", 2); time.sleep(.5); r, _ = run("print(location.href)", 2); check("也跳不走", "example" not in r["text"], r)
run("function twice(a,b){return a*2+(b||0)}; var kept=5"); r, _ = run("print(twice(4,1)+kept)"); check("定义过的函数和变量还在", r["text"] == "14" and "twice(a,b)" in r.get("made", ""), r)
r, _ = run("foo("); check("写错会说明", not r["ok"] and "出错" in r["text"], r)
print(f"{ok}/{n}")
