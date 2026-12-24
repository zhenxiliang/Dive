#!/usr/bin/env python3
"""热词库：常用词沉淀、手动纠正、应用名按读音认。不用模型。"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
ok = []
def t(n, v, i=""): ok.append(bool(v)); print("✓" if v else "✗", n, i)
r = call({"op": "words", "reset": True}); t("收录应用名（含系统应用）", r["apps"] > 60, f"{r['apps']} 个")
r = call({"op": "words", "see": ["帮我找小明的聊天记录", "小明", "给小明发消息", "搜索基础模型的课程", "基础模型排行榜", "学习基础模型"]}); t("用过三次的词自动收录", set(r["learned"]) == {"小明", "基础模型"}, str(r["learned"])); t("只用过一两次的不收", "排行榜" not in r["learned"])
r = call({"op": "words", "keep": [w for w in r["learned"] if w != "小明"]}); r = call({"op": "words", "see": ["小明"] * 4}); t("删掉的不再收", "小明" not in r["learned"])
r = call({"op": "words", "fixes": {"鸡魔": "基模", "腮信": "微信"}, "say": ["帮我搜一下鸡魔的课程", "打开腮信", "帮我打开无边际", "今天天气不错"]}); f = r["fixed"]
t("听错的词直接换掉", f[0][0] == "帮我搜一下基模的课程" and f[1][0] == "打开微信", f[1][0]); t("应用名按读音提示", "无边记" in f[2][1]); t("普通话不受影响", f[3] == ["今天天气不错", ""])
call({"op": "words", "reset": True}); print(f"{sum(ok)}/{len(ok)}")
