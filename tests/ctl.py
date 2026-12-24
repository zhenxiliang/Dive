#!/usr/bin/env python3
"""给 Dive（--dev 启动）发一条测试指令：ctl.py state | ctl.py '{"op":"run","text":"..."}'"""
import json, os, socket, sys
LANE = os.environ.get("LANE", "")  # 几份隐藏实例并排测时，各用各的通道
def call(o, timeout=60):
    s = socket.socket(socket.AF_UNIX); s.settimeout(timeout)
    s.connect(os.path.expanduser(f"~/Library/Application Support/Dive/test{LANE}.sock"))
    s.sendall((json.dumps(o) + "\n").encode()); b = b""
    while not b.endswith(b"\n"):
        d = s.recv(65536)
        if not d: break
        b += d
    return json.loads(b or b"{}")
if __name__ == "__main__":
    a = sys.argv[1]
    r = call(json.loads(a) if a.startswith("{") else {"op": a})
    print(r.pop("text")) if "text" in r else None
    print(json.dumps(r, ensure_ascii=False, indent=1))
