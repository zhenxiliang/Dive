#!/usr/bin/env python3
"""很小的字：看不清会不会自己放大，读得对不对。真实模型，只用 Safari。"""
import http.server, json, os, random, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl"); import base64
class P(H):
    """答案只画在画布上，网址和页面文字里都没有。"""
    k = ""
    def do_GET(self):
        if not self.path.startswith("/tiny"): return super().do_GET()
        b = open(os.path.dirname(os.path.abspath(__file__)) + "/tiny.html", encoding="utf-8").read().replace("%%K%%", base64.b64encode(P.k.encode()).decode()).replace("%%Z%%", size).encode()
        self.send_response(200); self.send_header("Cache-Control", "no-store"); self.send_header("Content-Type", "text/html; charset=utf-8"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
size = next((a for a in sys.argv[1:] if a.replace(".", "").isdigit()), "7")
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), P); threading.Thread(target=s.serve_forever, daemon=True).start()
random.seed(5); good = 0; n = 5
for i in range(n):
    k = "".join(random.choice("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") for _ in range(7)); P.k = k; subprocess.run(["open", "-g", "-a", "Safari", f"http://127.0.0.1:18080/tiny?{i}"]); time.sleep(1.6)
    at = os.path.getsize(T); n0 = len(call({"op": "state"})["said"]); call({"op": "run", "app": "Safari", "text": "右下角铭牌上 SERIAL 后面的序列号是什么" + ("" if "plain" not in sys.argv else "，不要用 zoom，直接看截图回答")}); t = time.time()
    while time.time() - t < 20:
        time.sleep(.15); st = call({"op": "state"})
        if not st["busy"]: break
    rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]; said = " ".join(st["said"][n0:]) + st["summary"]; ok = k in said.replace(" ", ""); good += ok
    print("✓" if ok else "✗", k, "|", said[:70].replace("\n", " "), "|", [r["line"][:24] for r in rows if r["k"] == "cmd"], f"{time.time()-t:.1f}s")
print(f"{good}/{n}")
