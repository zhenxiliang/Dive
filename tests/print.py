#!/usr/bin/env python3
"""只画在图上的字，过后按词翻不翻得到：数对得上名字、没有把盖住的算进来、画出来的密码框和真人验证不留。不用真模型。先开隐藏实例。"""
import glob, json, os, re, shutil, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
H = os.path.dirname(os.path.abspath(__file__)); T = tempfile.mkdtemp(); L = f"{H}/lab/PrintLab"; G = f"{T}/Print{LANE}Lab"
if not os.path.exists(L) or os.path.getmtime(L) < os.path.getmtime(L + ".swift"): subprocess.run(["swiftc", "-O", "-o", L, L + ".swift"], check=True, stderr=subprocess.DEVNULL)
shutil.copy(L, G); port = 8790 + int(LANE or 0); p = subprocess.Popen([G, "90", str(call({"op": "state"})["pid"])]); json.dump([["key right", "wait 500", "look"]] * 8 + [['done "看完了"']], open(T + "/s.json", "w"))
m = subprocess.Popen([sys.executable, H + "/mock.py", str(port), T + "/s.json", T + "/log"]); ok = n = 0
try:
    for _ in range(20):
        time.sleep(.4); r = call({"op": "pin", "app": f"Print{LANE}Lab"})
        if r.get("pid") == p.pid: break
    assert r.get("pid") == p.pid, r
    call({"op": "tasks", "clear": True}); call({"op": "mock", "port": port}); call({"op": "run", "app": f"Print{LANE}Lab", "text": "一张张看完"}); time.sleep(1)
    while call({"op": "state"})["busy"] and p.poll() is None: time.sleep(.2)
    assert p.poll() is None, f"练习窗口自己退出了（{p.returncode}）：3 是收到不是 Dive 发的按键，4 是被切到了前台。这次不算，什么都没记"
    time.sleep(1.5); disk = "".join(open(f, encoding="utf8").read() for f in glob.glob(os.path.expanduser(f"~/Library/Application Support/Dive/tasks-test{LANE}/*")))
    def find(q): return call({"op": "script", "app": f"Print{LANE}Lab", "lines": [f"recall 1:{q}" if isinstance(q, int) else f'recall "{q}"'], "reuse": True})["r"][0].replace("\\n", "\n")
    def t(what, good, why=""):
        global ok, n; n += 1; ok += bool(good); print("✓" if good else "✗", what, "" if good else why[:600])
    if "-v" in sys.argv: [print(find(i)[-700:]) for i in range(1, 10)]
    for what, q, want in [("名称是文字，数值是画的", "运行小时", r"运行小时[^；]*18,306"), ("盖在列表上的大图", "青禾书店 运费", r"415 ?元，欠 ?85 ?元"), ("价钱画在图片里", "陶土花盆", r"¥59 ?包邮[\s\S]*陶土花盆|陶土花盆[\s\S]*¥59 ?包邮"), ("盖着的另一个窗口", "安和冷运 电话", r"8650"), ("歪着的表，空格子不串位", "高远 住宿", r"高远 @\d+｜1,275 @(5|6)\d\d｜1,275"), ("小字", "违约金", r"0\.05%[\s\S]*4417-0926-KX"), ("英文小字", "third business day", r"Section 7\.3")]:
        r = find(q); t(what, re.search(want, r) and "图上的字" in r, r)
    figures = lambda s: re.findall(r"\d[\d.-]*\d(?:\(\?\))?", s); worn = re.search(r"let worn = \[(.*)\]", open(L + ".swift", encoding="utf8").read()).group(1); r = re.sub(r" @\d+", "", find(7).split("上面的控件里没有这些字）")[1].split("[那一轮")[0]); wrong = [x for x in figures(r) if x.replace("(?)", "") not in figures(worn)]
    t(f"很糊的照片：认错的 {len(wrong)} 个数带着 (?)", sum("(?)" in x for x in wrong) * 3 >= len(wrong) * 2, r); clear = find(6).split("上面的控件里没有这些字）")[1]; t("看得清的不带 (?)", "(?)" not in clear, clear)
    t("画出来的密码框，整轮不留", not re.search("K20931|云仓", disk + find(8))); t("画出来的真人验证，整轮不留", not re.search("88213|纪文清", disk + find(9)))
finally: p.kill(); m.kill(); call({"op": "tasks", "clear": True}); shutil.rmtree(T)
print(ok, "/", n); sys.exit(ok < n)
