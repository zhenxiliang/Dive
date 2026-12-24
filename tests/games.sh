#!/bin/zsh
# 连打几局不同种子，汇总胜负。用法：games.sh 7 11 23
cd "${0:A:h}/.."; R=${R:-/tmp}; rm -f $R/s_*.txt
for s in "$@"; do python3 tests/game.py $s $V > $R/s_$s.txt 2>&1; python3 tests/why.py > $R/w_$s.txt 2>&1; echo "种子$s $(grep -o "'over'.*'kills': [0-9]*" $R/s_$s.txt) $(grep -o '用时 [0-9]*s，[0-9]* 轮' $R/s_$s.txt)" >> $R/sum.txt; done; echo 完 >> $R/sum.txt
