#!/usr/bin/env python3
"""没有指令时，什么都不该发出去：静静开着、旁边有人聊天、任务做完之后。数的是真正发给 DeepSeek 的请求。"""
import json, os, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl")
def sent(at): b = [json.loads(l) for l in open(T, "rb").read()[at:].decode(errors="ignore").splitlines()]; return [r for r in b if r["k"] == "bill"]
ok = True
def check(name, good, more=""):
    global ok; ok &= good; print("✓" if good else "✗", name, more, flush=True)
at = os.path.getsize(T); time.sleep(8); check("开着不动 8 秒", not sent(at), f"发送 {len(sent(at))} 次")
TALK = ["你今天晚上回来吃饭吗", "我觉得那家店还可以就是有点贵", "他昨天跟我说他不想去了", "那个电影你看了没有", "下周我可能要去一趟上海", "孩子的作业写完了没", "这天气也太冷了吧", "我跟你说个事你别告诉别人", "你把那个杯子递给我一下", "刚才那个人是谁啊", "周末要不要去爬山", "我手机快没电了"]
at = os.path.getsize(T); r = call({"op": "aim", "lines": TALK, "ration": True}); b = sent(at)
check("旁边连着聊 12 句", len(b) <= 4 and all(x["in"] < 1500 for x in b), f"只问了 {len(b)} 次，都不带画面，共 {sum(x['in'] for x in b)} 字元，之后不再问")
call({"op": "run", "app": "Safari", "text": "页面往下滚一点"}); time.sleep(.6)
while call({"op": "state"})["busy"]: time.sleep(.1)
at = os.path.getsize(T); a = call({"op": "meter"})["capturing"]; time.sleep(17); m = call({"op": "meter"})
check("做完 17 秒后", not sent(at) and not m["capturing"], f"发送 {len(sent(at))} 次；屏幕捕捉 {'还开着' if m['capturing'] else '已停'}（刚做完时{'开着' if a else '没开'}）")
print("全部通过" if ok else "有没通过的")
