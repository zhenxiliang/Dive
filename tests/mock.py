#!/usr/bin/env python3
"""本地模拟模型。按 script.json 里的顺序逐轮返回命令，并记录收到的请求。"""
import http.server, json, sys, time
port, script, log = int(sys.argv[1]), sys.argv[2], sys.argv[3]
state = {"n": 0}
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):
        b = b'{"data":[]}'; self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        r = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        last = r["messages"][-1]["content"]; img = isinstance(last, list)
        t = last[0]["text"] if img else last
        plan = json.load(open(script)); i = min(state["n"], len(plan) - 1); state["n"] += 1
        with open(log, "a") as f: f.write(json.dumps({"t": time.time(), "i": i, "img": img, "think": r.get("thinking"), "msgs": len(r["messages"]), "last": t[:1500]}, ensure_ascii=False) + "\n")
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.send_header("Connection", "close"); self.end_headers()
        try:
            time.sleep(0.25)
            for line in plan[i]:
                for ch in (line + "\n"):
                    self.wfile.write(("data: " + json.dumps({"choices": [{"delta": {"content": ch}}]}) + "\n\n").encode()); self.wfile.flush(); time.sleep(0.004)
            self.wfile.write(b'data: {"choices":[],"usage":{"prompt_tokens":1,"completion_tokens":1}}\n\ndata: [DONE]\n\n'); self.wfile.flush()
        except BrokenPipeError: pass
        self.close_connection = True
http.server.ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
