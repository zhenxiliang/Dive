#!/usr/bin/env python3
"""换模型：本机假装一个挑剔的服务（不认 thinking、max_tokens、temperature），看能不能接上、切过去、切回来，密钥有没有带错地方。不花钱。"""
import http.server, json, os, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
seen = []; ok = []
def t(n, good, info=""): ok.append(bool(good)); print("✓" if good else "✗", n, info)
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def out(self, c, b, k="application/json"):
        self.send_response(c); self.send_header("Content-Type", k); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    log = None
    def do_GET(self):
        if self.log is not None: self.log.append(self.headers.get("Authorization") or "")
        seen.append(("GET", self.path, self.headers.get("Authorization") == "Bearer local", {}))
        self.out(200, json.dumps({"data": [{"id": x} for x in ("demo-1.2", "demo-1.2-vision-mini", "demo-1.2-vision")]}).encode())
    def do_POST(self):
        if self.log is not None: self.log.append(self.headers.get("Authorization") or "")
        r = json.loads(self.rfile.read(int(self.headers["Content-Length"]))); seen.append(("POST", self.path, self.headers.get("Authorization") == "Bearer local", r))
        for f in ("thinking", "max_tokens", "temperature"):
            if f in r: return self.out(400, json.dumps({"error": {"message": f"Unsupported parameter: '{f}'"}}).encode())
        last = r["messages"][-1]["content"]; txt = last if isinstance(last, str) else last[0]["text"]
        a = "\n".join(f"click #{i}" for i in (6, 2, 4, 1, 10)) if "58 加 7" in txt else "click 500 500\ndone \"好\"" if isinstance(last, list) else "say \"我是新模型\"\ndone \"好\""
        d = json.dumps({"choices": [{"delta": {"content": a + "\n"}}]}); u = json.dumps({"choices": [], "usage": {"prompt_tokens": 100, "completion_tokens": 9, "prompt_tokens_details": {"cached_tokens": 40}}})
        self.out(200, f"data: {d}\n\ndata: {u}\n\ndata: [DONE]\n\n".encode(), "text/event-stream")
s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=s.serve_forever, daemon=True).start(); base = f"http://127.0.0.1:{s.server_port}"
__import__("subprocess").run(["open", "-g", "-a", "Calculator"]); time.sleep(1); r = call({"op": "brain"}); t("一开始用 DeepSeek", r["id"] == "deepseek" and r["ready"])
t("不加密的外网地址不收", "error" in call({"op": "brain", "base": "http://a.example"}))
r = call({"op": "brain", "base": base, "name": "Demo 1.2 Vision", "check": True, "use": "other"})
t("按名字找到它自己的写法", r["model"] == "demo-1.2-vision", r["model"]); t("不认的参数自动去掉", r["refuses"] == ["max_tokens", "temperature", "thinking"], r["refuses"]); t("体检有结论", "读控件正确" in r["report"], r["report"])
t("DeepSeek 的密钥没发给它", all(x[2] for x in seen), f"{len(seen)} 次请求")
n = len(seen); call({"op": "run", "app": "计算器", "text": "这个窗口是做什么用的"}, 60); time.sleep(3); new = [x for x in seen[n:] if x[0] == "POST"]
t("切过去后，任务真的交给它", new and all(x[3]["model"] == "demo-1.2-vision" for x in new), f"{len(new)} 次"); t("告诉它自己是谁", new and "决策模型是 Demo 1.2 Vision" in json.dumps(new[0][3]["messages"][0], ensure_ascii=False))
t("没价格的如实记着", call({"op": "brain"})["unpriced"] > 0)
r = call({"op": "setup", "url": base, "model": ""}); t("只填 URL，先给名单", "选一个" in r["note"] and len(r["offers"]) == 3 and len(r["kept"]) == 3, r["note"])
r = call({"op": "setup", "url": base, "choose": "demo-1.2"}); t("从名单里选，选完就试", r["model"] == "demo-1.2" and "读控件" in r["note"], r["model"])
r = call({"op": "setup", "url": base, "model": "没有这个"}); t("写错了会说没有", "没有「没有这个」" in r["note"], r["note"])
r = call({"op": "setup", "url": "ftp://x"}); t("URL 不对会说", "URL 不对" in r["note"], r["note"])
n = len(seen); r = call({"op": "brain", "use": "deepseek"}); t("切回 DeepSeek", r["id"] == "deepseek" and r["ready"])
w = call({"op": "warm"}); t("DeepSeek 照常能连，假服务没再收到请求", "ms" in w and len(seen) == n, w)
# DeepSeek 那一栏也是 URL、API Key、模型三项
r = call({"op": "setup", "slot": "deepseek", "look": 1}); t("DeepSeek 那栏预先填好", r["first"] == ["https://api.deepseek.com", "deepseek-flash"] and r["genuine"] and r["ready"], r["first"])
keys = []; H.log = keys
r = call({"op": "setup", "slot": "deepseek", "url": base, "model": "demo-1.2-vision"}); t("换到别的地址又没填密钥：旧密钥不跟过去", not r["genuine"] and not r["saved"] and all(k in ("Bearer local", "") for k in keys), (r["note"], keys))
keys.clear(); r = call({"op": "setup", "slot": "deepseek", "url": base, "model": "Demo 1.2 Vision", "key": "made-up-key-1"}); t("填了新密钥：用新的，按名字找到模型", keys and all(k == "Bearer made-up-key-1" for k in keys) and r["model"] == "demo-1.2-vision" and r["ready"], (r["model"], sorted(set(keys))))
keys.clear(); call({"op": "brain", "use": "deepseek"}); n = len(seen); call({"op": "run", "app": "计算器", "text": "这个窗口是做什么用的"}, 60); time.sleep(3); new = [x for x in seen[n:] if x[0] == "POST"]; t("任务交给新换的模型，密钥也对", new and all(x[3]["model"] == "demo-1.2-vision" for x in new) and set(keys) == {"Bearer made-up-key-1"}, f"{len(new)} 次")
keys.clear(); r = call({"op": "setup", "slot": "deepseek", "url": base, "model": "demo-1.2"}); t("只换模型：密钥照用", r["model"] == "demo-1.2" and set(keys) == {"Bearer made-up-key-1"}, r["model"])
keys.clear(); r = call({"op": "setup", "slot": "deepseek", "restore": 1}); t("恢复 DeepSeek：别家的密钥不带过去，要重新填", r["base"] == "https://api.deepseek.com" and not r["saved"] and not r["ready"] and "重新填" in r["note"] and not keys, r["note"])
r = call({"op": "brain"}); t("没有密钥就不能用，也不会发", not r["ready"])
print(f"{sum(ok)}/{len(ok)}")
