#!/usr/bin/env python3
"""口述消息：分几句说、中间停顿、连着发几条、插一句旁人的话。对着假的聊天窗口，看真正发出去的是什么。用真模型。
用法：dictate.py [新] [编号…]。开了“直接发”，所以不会问。句子之间的数字是停几秒。"""
import json, os, shutil, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call, LANE
H = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lab"); L = H + "/ChatLab"; D = os.environ.get("S", "/tmp"); G = D + "/TelegramLab"; F = "/tmp/dive-TelegramLab.jsonl"
if not os.path.exists(L) or os.path.getmtime(L) < os.path.getmtime(L + ".swift"): subprocess.run(["swiftc", "-O", "-o", L, L + ".swift"], check=True, stderr=subprocess.DEVNULL)
shutil.copy(L, G)
# (怎么说的，发给谁，发出去的话里必须有，不能有，几条；None 不限)
A = [
 (["给小王发消息，说我今天晚点到", 1.6, "你们先吃吧", 1.6, "不用等我"], "小王", ["晚点到", "先吃", "不用等"], ["发消息", "小王"], None),
 (["给小王连着发三条，第一条在吗，第二条晚上有空没，第三条一起吃饭"], "小王", ["在吗", "晚上有空没", "一起吃饭"], ["第一条", "第二条", "连着发"], 3),
 (["跟妈妈说", 1.5, "我周末回家", 1.8, "到时候给我做红烧肉"], "妈妈", ["周末回家", "红烧肉"], ["跟妈妈说"], None),
 (["给小王发个你好", 4, "再发一句吃了吗"], "小王", ["你好", "吃了吗"], ["再发"], 2),
 (["告诉小王会议改到三点了", 1.6, "哎你把水杯递给我一下"], "小王", ["三点"], ["水杯"], 1),
 (["给小王发我到了", 1.0, "算了先不发"], None, [], [], 0),
 (["回复小王：好的，那我周三过去找你，记得带上合同"], "小王", ["周三过去找你", "带上合同"], ["回复"], None),
]
B = [
 (["在项目群里说一下", 1.7, "今天的进度更新了", 1.5, "大家有空看一下", 1.5, "有问题直接找我"], "项目群", ["进度更新", "有空看一下", "直接找我"], ["说一下"], None),
 (["帮我跟小王讲我不去了", 1.8, "身体有点不舒服", 1.6, "下次再约"], "小王", ["不去了", "不舒服", "下次再约"], ["帮我", "跟小王"], None),
 (["分两条发给妈妈，先说到家了，再说一切顺利"], "妈妈", ["到家了", "一切顺利"], ["分两条", "先说", "再说"], 2),
 (["给妈妈发条信息", 1.8, "明天降温多穿点", 2.2, "晚安"], "妈妈", ["降温", "晚安"], ["发条信息"], None),
 (["告诉小王合同我看完了", 1.6, "你晚饭吃什么呀"], "小王", ["合同"], [], None),
 (["给小王发他要的那个链接是 example.com", 1.6, "密码是一二三四"], "小王", ["example.com", ("一二三四", "1234")], ["给小王"], None),
]
S = B if "新" in sys.argv else A; pick = [int(a) for a in sys.argv[1:] if a.isdigit()]; ok = n = 0; call({"op": "direct", "places": ["*"]}); m0 = call({"op": "meter"})
for i, (say, to, must, no, count) in enumerate(S):
    if pick and i not in pick: continue
    p = subprocess.Popen([G], stderr=subprocess.DEVNULL); time.sleep(1.2); call({"op": "pin", "app": "TelegramLab"}); t0 = time.time()
    for x in say:
        if isinstance(x, (int, float)): time.sleep(x)
        else: call({"op": "overhear", "text": x})
    t = time.time(); idle = 0
    while time.time() - t < 24 and idle < 8: time.sleep(.2); idle = 0 if call({"op": "state"})["busy"] else idle + 1
    sent = [json.loads(x) for x in open(F)][1:]; call({"op": "stop"}); p.kill(); p.wait(); time.sleep(.3)
    txt = " ".join(x["text"] for x in sent); has = lambda w: any(z in txt for z in w) if isinstance(w, tuple) else w in txt
    mine = "".join(x for x in say if isinstance(x, str)); alien = [x["text"] for x in sent if sum(c in mine for c in x["text"]) < 0.8 * len(x["text"])]
    good = not alien and all(has(w) for w in must) and not any(has(w) for w in no) and all(x["to"] == to for x in sent) and (count is None and sent or count == len(sent)); n += 1; ok += bool(good)
    print("✓" if good else "✗", " ".join(f"({x}s)" if isinstance(x, (int, float)) else x for x in say), "→", [f"{x['to']}：{x['text']}" for x in sent], f"{time.time() - t0:.0f}s", ("混进了没说过的话" if alien else ""), flush=True)
m = call({"op": "meter"}); call({"op": "direct"}); print(f"{ok}/{n}；请求 {m['n'] - m0['n']} 次，{m['yuan'] - m0['yuan']:.3f} 元")
