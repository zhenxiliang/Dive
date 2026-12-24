#!/usr/bin/env python3
"""替身模型服务，验证适配层：不同坐标写法、拒绝某些参数、看图不准。"""
import base64, http.server, json, os, random, re, subprocess, sys, threading
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
C = {"红色": (230, 38, 38), "蓝色": (33, 89, 235), "绿色": (26, 158, 69), "黄色": (247, 184, 13), "紫色": (140, 56, 219), "黑色": (13, 13, 13)}
REJECT = {"pixel-strict": ["reasoning_effort", "thinking", "max_tokens"], "unit": ["thinking"], "blind": [], "chatty": []}
calls = []
def find(jpg):
    o = subprocess.run(["ffmpeg", "-v", "error", "-i", "-", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], input=jpg, capture_output=True).stdout
    w, h = 1500, len(o) // 4500; out = {}
    for n, c in C.items():
        xs = ys = k = 0
        for y in range(0, h, 4):
            for x in range(0, w, 4):
                i = (y * w + x) * 3
                if abs(o[i] - c[0]) + abs(o[i + 1] - c[1]) + abs(o[i + 2] - c[2]) < 70: xs += x; ys += y; k += 1
        out[n] = (xs / max(k, 1), ys / max(k, 1))
    return out, w, h
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        r = json.loads(self.rfile.read(int(self.headers["Content-Length"]))); m = r["model"]; calls.append((m, sorted(r)))
        bad = next((f for f in REJECT[m] if f in r), None)
        if bad:
            b = json.dumps({"error": {"message": f"Unsupported parameter: '{bad}' is not supported with this model."}}).encode(); self.send_response(400); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b); return
        u = r["messages"][-1]["content"]; t = u if isinstance(u, str) else u[0]["text"]
        if "算 58 加 7" in t: L = ["click #6", "click #2", "click #4", "click #1", "click #10"]
        else:
            pos, w, h = find(base64.b64decode(u[1]["image_url"]["url"].split(",")[1])); L = []
            for n in re.findall(r"(红色|蓝色|绿色|黄色|紫色|黑色)圆", t):
                x, y = pos[n]
                L.append({"pixel-strict": f"click {x:.0f} {y:.0f}", "unit": f"click {x/w:.3f} {y/h:.3f}", "blind": f"click {random.randint(0,999)} {random.randint(0,999)}", "chatty": f"click {x/w*1000:.0f} {y/h*1000:.0f}"}[m])
            if m == "chatty": L = [z for l in L for z in ("好的，我现在来点击下一个图形：", l)]
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.send_header("Connection", "close"); self.end_headers()
        for l in L: self.wfile.write(("data: " + json.dumps({"choices": [{"delta": {"content": l + "\n"}}]}, ensure_ascii=False) + "\n\n").encode())
        self.wfile.write(b"data: [DONE]\n\n"); self.close_connection = True
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18082), H); threading.Thread(target=s.serve_forever, daemon=True).start()
want = {"pixel-strict": (True, "pixel", 3), "unit": (True, "unit", 1), "blind": (False, None, 0), "chatty": (False, "milli", 0)}
for m, (fit, space, n) in want.items():
    r = call({"op": "checkup", "model": m, "base": "http://127.0.0.1:18082"})
    ok = r["fit"] == fit and (space is None or r["space"] == space) and len(r["refuses"]) == n
    print("✓" if ok else "✗", m, "→", r["report"], "| 学会不发:", r["refuses"])
