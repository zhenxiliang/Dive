#!/usr/bin/env python3
"""应用内更新：正常的能换上并自己重开；被改过的、别人签名的、更旧的、没下完整的都装不进去，旧版要原样留着。
全在 $S 里做，用本机的假发布页，不碰“应用程序”里的 Dive，也不联网。"""
import hashlib, http.server, json, os, shutil, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__)); os.environ["LANE"] = "7"
from ctl import call
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); D = os.environ["S"] + "/update"; shutil.rmtree(D, ignore_errors=True); os.makedirs(D + "/live"); ID = "Dive Local Signing"
run = lambda *a: subprocess.run(a, check=True, capture_output=True); ver = lambda p: subprocess.run(["plutil", "-extract", "CFBundleShortVersionString", "raw", p + "/Contents/Info.plist"], capture_output=True, text=True).stdout.strip()
sound = lambda p: subprocess.run(["codesign", "--verify", "--strict", "--deep", p], capture_output=True).returncode == 0
def make(name, version, sign=ID, after=None):
    a = f"{D}/{name}/Dive.app"; os.makedirs(os.path.dirname(a)); run("cp", "-Rc", R + "/build/stage/Dive.app", a); run("plutil", "-replace", "CFBundleShortVersionString", "-string", version, a + "/Contents/Info.plist")
    run("codesign", "--force", "--sign", sign, "--identifier", "local.dive.agent", "--options", "runtime", "--entitlements", R + "/Dive.entitlements", a)
    if after: after(a)
    z = f"{D}/{name}.zip"; run("ditto", "-c", "-k", "--keepParent", a, z); return z
def spoil(a): open(a + "/Contents/Resources/LICENSE-llama.cpp", "a").write("x")
Z = {"好的": make("good", "9.9"), "被改过的": make("spoiled", "9.9", after=spoil), "别人签名的": make("other", "9.9", sign="-"), "更旧的": make("old", "0.1")}
feed = {}
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        b = json.dumps(feed).encode() if s.path == "/feed" else open(D + s.path, "rb").read()
        s.send_response(200); s.send_header("Content-Length", str(len(b))); s.end_headers(); s.wfile.write(b)
    def log_message(s, *a): pass
http.server.ThreadingHTTPServer.handle_error = lambda *a: None  # 对方中途不要了，不算错
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start(); U = f"http://127.0.0.1:{srv.server_port}"
def offer(z, tag="v9.9", size=None, digest=None):
    b = open(z, "rb").read(); feed.clear(); feed.update(tag_name=tag, body="改了几处", assets=[{"name": "Dive-update.zip", "browser_download_url": f"{U}/{os.path.basename(z)}", "size": size or len(b), "digest": "sha256:" + (digest or hashlib.sha256(b).hexdigest())}])
app = D + "/live/Dive.app"; run("cp", "-Rc", R + "/build/stage/Dive.app", app); was = ver(app); ok = []
def t(n, v, i=""): ok.append(bool(v)); print("✓" if v else "✗", n, i, flush=True)
def up():
    subprocess.run(["open", "-n", "-g", app, "--args", "--dev", "--headless", "--lane=7"], check=True)
    return wait()
def wait(not_pid=0):
    for _ in range(100):
        try:
            p = call({"op": "state"})["pid"]
            if p != not_pid: return p
        except Exception: pass
        time.sleep(.1)
pid = up()
try:
    for name, args, word in [("被改过的", {}, "签名"), ("别人签名的", {}, "签名"), ("更旧的", {}, "不比现在的新"), ("好的", dict(digest="0" * 64), "不一样"), ("好的", dict(size=1000), "不一样")]:
        offer(Z[name], **args); r = call({"op": "update", "feed": U + "/feed", "over": app}, 60)["r"]; left = [x for x in os.listdir(D + "/live") if x != "Dive.app"]
        t(f"{name}{'（' + '、'.join(args) + ' 对不上）' if args else ''}装不进去", word in r and ver(app) == was and sound(app) and not left, r)
    offer(Z["好的"], tag="v" + was); t("版本一样就不更新", call({"op": "update", "feed": U + "/feed", "over": app})["r"] == "没有更新的")
    offer(Z["好的"]); t0 = time.time(); r = call({"op": "update", "feed": U + "/feed"}, 60); new = wait(pid)
    t("换上新版并自己重开", r["r"] == "换上了 9.9" and new and ver(app) == "9.9" and sound(app) and os.listdir(D + "/live") == ["Dive.app"], f"{r['r']}，{time.time() - t0:.1f} 秒，新进程 {new}"); pid = new or pid
finally:
    subprocess.run(["kill", str(pid)]); srv.shutdown(); LS = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    # 免得启动台里多出几个 Dive。
    for x in [app] + [f"{D}/{n}/Dive.app" for n in ("good", "spoiled", "other", "old")]: subprocess.run([LS, "-u", x], capture_output=True)
    shutil.rmtree(D, ignore_errors=True)
print(f"{sum(ok)}/{len(ok)}")
