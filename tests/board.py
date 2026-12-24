#!/usr/bin/env python3
"""看图点坐标的校准：画布没有控件信息，只能看图点。用法：board.py [大小=44] [种子…]"""
import http.server, json, os, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from task import task
LOG = []; HERE = os.path.dirname(os.path.abspath(__file__))
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        n = self.path.split("?")[0].strip("/")
        b = open(HERE + "/" + n, "rb").read() if n in ("board.html", "form.html", "paint.html", "garden.html", "garden2.html", "gate.html", "drag.html", "watch.html", "plant.html", "tiny.html", "hands.html") else b""
        self.send_response(200 if b else 404); self.send_header("Content-Type", "text/html; charset=utf-8"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        LOG.append(json.loads(self.rfile.read(int(self.headers["Content-Length"])))); self.send_response(204); self.end_headers()
def show(url):
    """在后台 Safari 窗口里打开测试页，露出来但不抢焦点。"""
    import subprocess
    from ctl import call
    subprocess.run(["open", "-g", "-a", "Safari", url]); time.sleep(1.0); call({"op": "script", "app": "Safari", "lines": ["place center 2", "front"]})
if __name__ == "__main__":
    s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
    size = int(sys.argv[1]) if len(sys.argv) > 1 else 44; tot = hit = 0
    for seed in [int(x) for x in sys.argv[2:]] or [3]:
        LOG.clear()
        from ctl import call
        show(f"http://127.0.0.1:18080/board.html?s={seed}&z={size}")
        names = next((l["ready"] for l in LOG if "ready" in l), [])
        want = names[:]; task("依次点一下页面里的这些图形，每个只点一次：" + "、".join(want), 25, app="Safari")
        c = [l for l in LOG if "near" in l]; got = [l["near"] for l in c if l["ok"]]
        tot += len(want); hit += len(set(got) & set(want))
        print("   点击:", [(l["near"], l["dx"], l["dy"], "中" if l["ok"] else "偏") for l in c])
    print(f"命中 {hit}/{tot}")
