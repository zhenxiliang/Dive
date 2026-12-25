#!/usr/bin/env python3
"""时间框真的填上没有；长名字的柱状图叠不叠字；流程图由本机排，加一步不丢别的。不用模型。画面存到 $S/neat/，要自己看。"""
import json, os, re, sys, time
sys.path.insert(0, os.path.dirname(__file__))
import seven as V
from ctl import call
D = os.environ.get("S", "/tmp") + "/neat"; os.makedirs(D, exist_ok=True); V.D = D; ok = []
def t(n, v, i=""): ok.append(bool(v)); print("✓" if v else "✗", n, i, flush=True)
w = V.Web("data:text/html;charset=utf-8,<title>t</title><body style='font:20px sans-serif'><label>送达时间 <input id=a type=time></label><p><label>日期 <input id=b type=date></label><p><label>会议 <input id=c type=datetime-local></label><p><label>备注 <input id=d></label><p><label>起床 <input id=e type=time value=07:15></label>", "Neat"); V.pin(w.name, w.p.pid)
vals = lambda: dict(json.loads(w.do("js JSON.stringify([...document.querySelectorAll('input')].map(x=>[x.id,x.value]))"))); look = lambda: call({"op": "observe", "app": w.name})["text"]
def run(*l): return call({"op": "script", "app": w.name, "lines": list(l)}, 60)["r"]
def boxes(name): return [p for p in call({"op": "ink"})["places"] if any(name in n for n in [p["name"]])]
def draw(n, *l): R = run("clear", "sheet screen", 'ink <svg viewBox="0 0 1600 900">', *l, "ink </svg>", "svg"); time.sleep(.5); call({"op": "ink", "on": "light", "save": f"{D}/{n}.jpg"}); P = call({"op": "ink"})["places"]; return P
def apart(P):
    """字和字不压在一起。"""
    W = [p["at"] for p in P if p["text"]]; bad = []
    for i, a in enumerate(W):
        for b in W[i + 1:]:
            x = min(a[0] + a[2], b[0] + b[2]) - max(a[0], b[0]); y = min(a[1] + a[3], b[1] + b[3]) - max(a[1], b[1])
            if x > 10 and y > min(a[3], b[3]) * .35: bad.append((a, b))
    return bad
try:
    run("sheet screen", 'ink <rect x="1" y="1" width="9" height="9"/>', "svg")
    s = look(); ids = {m[2]: m[1] for m in re.finditer(r'#(\d+) time "([^"]*)"', s)}; t("时间框是一格，没填就说没填", len(ids) == 4 and s.count("没填") == 3 and "07:15" in s and "stepper" not in s, str([l.strip() for l in s.split("\n") if " time " in l]))
    for k, v, want in (("送达时间", "19:30", ("a", "19:30")), ("日期", "2026-12-31", ("b", "2026-12-31")), ("会议", "12月26日 下午3点半", ("c", "2026-12-26T15:30")), ("起床", "0:05", ("e", "00:05")), ("送达时间", "12:00", ("a", "12:00")), ("日期", "2027-02-28", ("b", "2027-02-28"))):
        r = run(f'set #{ids[k]} "{v}"')[0]; t(f"{k} 写 {v}", vals()[want[0]] == want[1], f"{r} 页面里 {vals()[want[0]]}")
    r = run(f'set #{ids["日期"]} "明天"')[0]; t("看不懂的不乱填", "fail" in r and vals()["b"] == "2027-02-28", r)
    long5 = "发布会全程｜ChatGPT 实时操作电脑|34.9\n以光一般的速度与你的电脑交互|30.4\n贾维斯雏形？挑战 Robot 测试|22.3\n只动嘴，不动手！新功能初体验|20.4\nGPT Skydive 清理崩铁日常演示|18.1"
    C = lambda rows, k="bar", more="": f'ink <chart id="图" type="{k}" title="播放量（万）" x="60" y="60" width="1480" height="780"{more}>\n{rows}\n</chart>'
    for n, rows, k in (("五个长名字", long5, "bar"), ("十个长名字", long5 + "\n" + long5.replace("|", "（二）|", 1).replace("以光", "再以光").replace("贾维斯", "新贾维斯").replace("只动嘴", "还是只动嘴").replace("GPT Sky", "又一个 GPT Sky"), "bar"), ("短名字", "一月|30\n二月|45\n三月|60\n四月|-15", "bar"), ("两组长名字", "名称|今年|去年\n华东地区线下门店销售合计|30|22\n华南地区线上旗舰店销售合计|45|41\n其他|12|9", "bar"), ("折线长名字", long5, "line")):
        draw("图-" + n, C(rows, k)); P = draw("图-" + n, C(rows, k)); b = apart(P); t(f"柱状图 {n}", P and not b, f"{len(P)} 笔，叠在一起 {len(b)} 处 {[[[round(z) for z in y] for y in x] for x in b[:1]]}")
    F = lambda x: f'ink <flow id="流程" title="网购流程" x="40" y="40" width="1520" height="820">\n{x}\n</flow>'
    steps = ["下单付款", "商家接单", "仓库拣货打包", "快递揽收", "干线运输", "分拨中心中转", "网点派送", "签收验货", "确认收货", "平台结算货款", "评价售后", "交易完成"]
    def check(n, x, names):
        P = draw("流程-" + n, F(x)); B = [p for p in P if not p["text"] and any(p["name"].endswith(":" + s) for s in names) and "→" not in p["name"]]; b = apart(P); hit = [1 for i, a in enumerate(B) for c in B[i + 1:] if min(a["at"][0] + a["at"][2], c["at"][0] + c["at"][2]) - max(a["at"][0], c["at"][0]) > 1 and min(a["at"][1] + a["at"][3], c["at"][1] + c["at"][3]) - max(a["at"][1], c["at"][1]) > 1]
        over = [p["name"] for p in P if p["text"] and "→" in p["name"] for q in B if min(p["at"][0] + p["at"][2], q["at"][0] + q["at"][2]) - max(p["at"][0], q["at"][0]) > 6 and min(p["at"][1] + p["at"][3], q["at"][1] + q["at"][3]) - max(p["at"][1], q["at"][1]) > p["at"][3] * .4]; b += over
        t(f"流程图 {n}", len(B) == len(names) and not b and not hit, f"{len(B)}/{len(names)} 步，框叠 {len(hit)}，字叠 {len(b)}")
    base = " -> ".join(steps) + "\n签收验货 -> 退货退款 | 有问题\n退货退款 -> 交易完成"
    check("十二步", base, steps + ["退货退款"]); check("加一步", base.replace("网点派送 ->", "网点派送 -> 快递员打电话 ->"), steps + ["退货退款", "快递员打电话"]); check("三步", "写 → 改 → 发", ["写", "改", "发"])
    check("判断", "开始 -> 能联网吗？\n能联网吗？ -> 自动下载 | 能\n能联网吗？ -> 换离线安装包 | 不能\n自动下载 -> 校验文件对不对？\n换离线安装包 -> 校验文件对不对？\n校验文件对不对？ -> 安装完成 | 对\n校验文件对不对？ -> 自动下载 | 不对", ["开始", "能联网吗？", "自动下载", "换离线安装包", "校验文件对不对？", "安装完成"])
    check("请假", "员工提交申请 -> 主管审批？\n主管审批？ -> 人事备案 | 同意\n主管审批？ -> 退回修改 | 不同意\n退回修改 -> 员工提交申请\n人事备案 -> 超过三天？\n超过三天？ -> 总经理审批 | 是\n超过三天？ -> 批准 | 否\n总经理审批 -> 批准", ["员工提交申请", "主管审批？", "人事备案", "退回修改", "超过三天？", "总经理审批", "批准"])
    check("一分三", "收到反馈 -> 分类\n分类 -> 产品问题 -> 排进版本 -> 回复用户\n分类 -> 使用疑问 -> 发教程 -> 回复用户\n分类 -> 退款 -> 财务处理 -> 回复用户", ["收到反馈", "分类", "产品问题", "排进版本", "回复用户", "使用疑问", "发教程", "退款", "财务处理"])
finally: call({"op": "script", "app": w.name, "lines": ["clear"]}); call({"op": "stop"}); w.p.kill()
print(f"{sum(ok)}/{len(ok)}")
