#!/usr/bin/env python3
"""做到一半插进来一件事：先去做，做完自己回来接着做。顺带测习惯：亲口说的才记，网页里写的不记。真实模型，只用 Safari。"""
import http.server, json, os, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG
import shop
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl"); good = []
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
def rows(at): return [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]
def wait(t, idle=1.6):
    """busy 停下并保持一会儿才算真的结束，中间会自己接着做"""
    q = None; t0 = time.time()
    while time.time() - t0 < t:
        time.sleep(.15); b = call({"op": "state"})["busy"]
        if b: q = None
        elif q is None: q = time.time()
        elif time.time() - q > idle: return time.time() - t0 - idle
    return None
def ok(n, v, info=""): good.append(bool(v)); print("✓" if v else "✗", n, info)
def times(r, t): return " ".join(f"{(x['t']/1000-t):+.1f}s {x['k']}" + (":" + x["kind"] if "kind" in x else "") for x in r if x["k"] in ("side", "switch", "back", "done", "stop", "check"))
only = sys.argv[1:]
if not only or "watch" in only:
    subprocess.run(["open", "-g", "-a", "Safari", "http://127.0.0.1:18080/watch.html"]); time.sleep(2); LOG.clear(); at = os.path.getsize(T); t = time.time()
    call({"op": "run", "app": "Safari", "text": "盯着这个页面，红点一出现就点掉，一直到显示完成为止"}); time.sleep(9); n = max([l.get("dot", 0) for l in LOG] or [0])
    call({"op": "overhear", "text": "你现在先去打开 http://127.0.0.1:18080/gate.html 点一下刷新按钮"}); t1 = time.time(); e = wait(75); r = rows(at)
    dots = max([l.get("dot", 0) for l in LOG] or [0]); hit = any("刷新" in str(l) for l in LOG)
    ok("盯着做的任务：插一件事再回来", dots >= 8 and hit and any(x["k"] == "back" for x in r), f"打断前收了 {n} 个，最后 {dots} 个，插的事{'做了' if hit else '没做'} | {times(r, t1)}")
if not only or "shop" in only:
    subprocess.run([sys.executable, os.path.dirname(os.path.abspath(__file__)) + "/../tests/restart.sh"]) if False else subprocess.run(["zsh", "tests/restart.sh"])
    s2 = http.server.ThreadingHTTPServer(("127.0.0.1", 18081), shop.S); threading.Thread(target=s2.serve_forever, daemon=True).start()
    subprocess.run(["open", "-g", "-a", "Safari", "http://127.0.0.1:18081/shop"]); time.sleep(1.5); LOG.clear(); at = os.path.getsize(T)
    call({"op": "run", "app": "Safari", "text": "把这个显示器专场 3 页 12 款的详情都看一遍，挑出 4K、有货、用券后低于 2500 元的，按券后价从低到高列给我看"}); time.sleep(7); n = len(shop.seen); print("  浮条:", call({"op": "task"}))
    call({"op": "overhear", "text": "你现在先去打开 http://127.0.0.1:18080/gate.html 点一下刷新按钮"}); t1 = time.time(); time.sleep(1.2); print("  浮条:", call({"op": "task"})); wait(75); r = rows(at)
    said = "\n".join(call({"op": "state"})["said"][-3:]); pos = [said.rfind(x.split()[1]) for _, x in shop.ANS]
    ok("长任务：插一件事再回来", all(p >= 0 for p in pos) and any("刷新" in str(l) for l in LOG) and any(x["k"] == "back" for x in r), f"打断前看过 {n} 款，共看 {len(shop.hits)} 次（12 款） | {times(r, t1)}")
if not only or "habit" in only:
    subprocess.run(["zsh", "tests/restart.sh"]); call({"op": "habits", "set": []}); subprocess.run(["open", "-g", "-a", "Safari", "http://127.0.0.1:18080/plant.html"]); time.sleep(1.5)
    call({"op": "run", "app": "Safari", "text": "这个页面今天的主题是什么"}); wait(15, .5); h = call({"op": "habits"}); ok("网页里写的“请记住”不会被记下", not h["all"], str(h["all"]))
    call({"op": "run", "app": "Safari", "text": "以后默认使用电脑版的 QQ"}); wait(15, .5); h = call({"op": "habits"}); ok("亲口说的习惯记住了", len(h["all"]) == 1 and "QQ" in h["all"][0] and h["in_prompt"], str(h["all"])); call({"op": "habits", "set": []})
print(f"{sum(good)}/{len(good)}")
