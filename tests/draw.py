import subprocess, http.server, os, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from board import H, LOG
from task import task
from ctl import call
s = http.server.ThreadingHTTPServer(("127.0.0.1", 18080), H); threading.Thread(target=s.serve_forever, daemon=True).start()
subprocess.run(["open", "-g", "-a", "Safari", "http://127.0.0.1:18080/paint.html"]); time.sleep(2)
task(sys.argv[1], 50, app="Safari"); print("笔画", max([l.get("stroke", 0) for l in LOG] or [0]))
png = [l["png"] for l in LOG if "png" in l]
if len(sys.argv) > 2 and png: import base64; open(sys.argv[2], "wb").write(base64.b64decode(png[-1].split(",")[1]))
