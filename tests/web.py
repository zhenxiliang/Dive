#!/usr/bin/env python3
"""网页操作：表单、弹层、滚动到远处的条目。页面自己回报结果，不听模型的一面之词。"""
import http.server, os, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG, show
from task import task
from ctl import call
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
def fresh(q=""): LOG.clear(); show("http://127.0.0.1:18080/form.html?%s%d" % (q, time.time()))
which = sys.argv[1:] or ["form", "far", "mute"]
if "form" in which:
    fresh(); task("把报名表填好：姓名张小海，城市杭州，备注写不吃辣，要午餐，自我介绍写喜欢爬山，然后点下一步，选下午场", 45, app="Safari")
    r = next((l for l in LOG if "s" in l), None); print("   页面收到:", r)
    print("✓ 表单" if r and (r["n"], r["c"], r["t"], r["k"], r["e"].strip(), r["s"]) == ("张小海", "杭州", "不吃辣", True, "喜欢爬山", "下午场") else "✗ 表单")
if "far" in which:
    fresh(); task("往下找到第 57 期，点它的查看", 45, app="Safari")
    r = [l["open"] for l in LOG if "open" in l]; print("   页面收到:", r, "滚动", [l["y"] for l in LOG if "y" in l][-3:]); print("✓ 远处条目" if r == [57] else "✗ 远处条目")
if "mute" in which:
    fresh("mute"); st, _ = task("找到第 33 期，点它的查看", 40, app="Safari")
    r = [l["open"] for l in LOG if "open" in l]; print("   页面收到:", r); print("✓ 无反馈页面" if r and set(r) == {33} and len(r) <= 4 and st["summary"] != "超时" else "✗ 无反馈页面")
