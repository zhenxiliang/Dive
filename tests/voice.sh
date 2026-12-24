#!/bin/zsh
# 用录音跑完整语音链路，模型用本地模拟。用法：voice.sh 录音…
cd "${0:A:h}/.."; S=${S:-/tmp}; T=~/Library/Logs/Dive/test.jsonl; N=$(wc -l < $T); rm -f $S/mock.log
python3 tests/mock.py 18999 $S/plan.json $S/mock.log & M=$!; sleep 0.3
python3 tests/ctl.py '{"op":"mock","port":18999}' >/dev/null
for f in "$@"; do python3 tests/ctl.py "{\"op\":\"play\",\"app\":\"计算器\",\"file\":\"$f\"}" | tr -d '\n'; echo " $(basename $f)"; done; sleep 0.4; kill $M
tail -n +$((N+1)) $T | python3 -c "
import sys,json
for l in sys.stdin:
    d=json.loads(l); print(d['t']%100000, d['k'], d.get('goal') or d.get('s') or d.get('line') or '')"
