#!/usr/bin/env python3
"""用真实模型跑一个任务并打印每步。用法：task.py "任务" [超时秒] [起始应用=计算器]
起始应用必须写明，测试不会去看用户正在用的窗口。"""
import json, os, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
def task(text, limit=50, show=True, app="计算器"):
    at = os.path.getsize(T); t0 = time.time(); r = call({"op": "run", "text": text, "app": app}); assert "error" not in r, r
    while time.time() - t0 < limit:
        time.sleep(0.15); s = call({"op": "state"})
        if s["confirm"]: print("  需要确认：", s["confirm"], "→ 测试里一律拒绝"); call({"op": "deny"})
        if not s["busy"]: break
    else: call({"op": "stop"}); s = call({"op": "state"}); s["summary"] = "超时"
    with open(T) as f: f.seek(at); rows = [json.loads(l) for l in f]
    if show:
        print(f"== {text}  [{time.time()-t0:.1f}s] → {s['summary'] or s['status']}")
        cut = [i for i, r in enumerate(rows) if r['k'] == 'gen']
        if len(cut) > 9: rows, more = rows[:cut[8] + 1], len(cut) - 9; print(f'   （后面还有 {more} 步没列出）')
        for r in rows:
            if r["k"] == "gen": print(f"   第{r['step']}步 看屏{r['obs']}ms 首字{r['ttft']}ms 首条{r['line']}ms 全部{r['total']}ms 输入{r['in']}(缓存{r['hit']}) 输出{r['out']} 控件{r['ax']} 图{int(r['img'])} 思考{int(r['think'])}")
            elif r["k"] == "cmd": print(f"     {r['line']}  ⇒ {r['r']}")
            elif r["k"] == "bad": print("     看不懂:", r["line"])
            elif r["k"] in ("confirm", "fill_fallback", "capture_error"): print("    ", r)
    return s, rows
if __name__ == "__main__": task(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 50, app=sys.argv[3] if len(sys.argv) > 3 else "计算器")
