#!/bin/zsh
# 改了 icon.swift 之后运行这个，重新生成 Dive.icns。
set -e; cd "${0:A:h}"; T=$(mktemp -d); swiftc -O icon.swift -o $T/icon; mkdir $T/Dive.iconset
for z in 16 32 128 256 512; do $T/icon i $T/Dive.iconset/icon_${z}x${z}.png $z; $T/icon i $T/Dive.iconset/icon_${z}x${z}@2x.png $((z*2)); done
iconutil -c icns $T/Dive.iconset -o Dive.icns; $T/icon i Dive-1024.png 1024; rm -rf $T; echo 好了
