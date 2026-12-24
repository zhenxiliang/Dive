#!/bin/zsh
# 只重启隐藏的测试实例，不碰用户正在用的 Dive。
cd "${0:A:h}/.."
P=$(python3 tests/ctl.py state 2>/dev/null | sed -n 's/.*"pid": \([0-9]*\).*/\1/p'); [ -n "$P" ] && kill $P && while kill -0 $P 2>/dev/null; do sleep 0.05; done
open -n -g build/stage/Dive.app --args --dev --headless
for i in {1..60}; do python3 tests/ctl.py state >/dev/null 2>&1 && exit 0; sleep 0.1; done; exit 1
