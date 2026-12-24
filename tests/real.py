#!/usr/bin/env python3
"""真实网站，只浏览：不登录、不发布、不互动。结论由人对照网页核对，这里把页面上的原文一起打出来。"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
C = {
 "bili": ("https://www.bilibili.com", "在 B站搜索 基础模型，按最多播放排序，告诉我前 3 个视频的标题、UP主和播放量，不要打开视频"),
 "douban": ("https://movie.douban.com/top250", "豆瓣电影 Top 250 里排第 28 名和第 53 名的分别是什么电影，评分多少"),
 "smzdm": ("https://www.smzdm.com", "在什么值得买搜索 4K 显示器，把前 5 条的名字和价格列给我"),
 "xianyu": ("https://www.goofish.com", "在闲鱼搜索 显示器，把前 5 个的标题和价格列给我"),
 "xhs": ("https://www.xiaohongshu.com/explore", "看看小红书发现页现在前 3 篇笔记的标题、作者和点赞数"),
 "xianyu2": ("https://www.goofish.com", "在闲鱼搜 27寸 4K 显示器，价格 300 到 800，只看个人闲置，列出前 5 个的标题和价格，不要点进商品"),
 "xhs2": ("https://www.xiaohongshu.com/explore", "在小红书搜 通勤背包推荐，打开第一屏里点赞最多的那篇，总结它说了什么，只看，不要点赞收藏评论"),
 "xhs3": ("https://www.xiaohongshu.com/explore", "在小红书搜 静音机械键盘，列出前 3 篇的标题和点赞数，不要点进去"),
 "douyin": ("https://www.douyin.com/search/%E5%9F%BA%E7%A1%80%E6%A8%A1%E5%9E%8B?type=video", "告诉我抖音上搜 基础模型 的前 3 个视频标题"),
}
for k in [a for a in sys.argv[1:] if a in C] or C:
    url, goal = C[k]; subprocess.run(["open", "-g", "-a", "Safari", url]); time.sleep(4); at = os.path.getsize(T); n0 = len(call({"op": "state"})["said"]); t = time.time()
    call({"op": "run", "app": "Safari", "text": goal}); q = None
    while time.time() - t < 45:
        time.sleep(.2); st = call({"op": "state"})
        if st["confirm"]: print("   要确认，测试里拒绝：", st["confirm"]); call({"op": "deny"})
        if not st["busy"]: break
    else: call({"op": "stop"})
    el = time.time() - t; call({"op": "script", "app": "Safari", "lines": ['menu "Window" "Mute This Tab"']})
    rows = [json.loads(x) for x in open(T, "rb").read()[at:].decode().splitlines()]; c = [r for r in rows if r["k"] == "cmd"]
    print(f"== {k}  {el:.0f}s，{sum(r['k']=='gen' for r in rows)} 轮"); print("   做了:", " / ".join(r["line"][:46] + (" ✗" + r["r"][5:60] if r["r"].startswith("fail") else "") for r in c)[:900]); call({"op": "observe", "app": "Safari", "save": os.environ.get("SHOTS", "/tmp") + f"/v_{k}.jpg"}); print("   回答:", ("\n        ".join(st["said"][n0:]) or st["status"])[:900])
