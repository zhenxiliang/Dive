#!/bin/zsh
# 编译并用固定证书签名。签名标识不变，所以更新后系统权限可以保留。
set -e
cd "${0:A:h}"
mkdir -p build
# 默认编到 build/stage 供测试；./build.sh release 编出正式版 build/release/Dive.app，再由 package.sh 装好、打包。
# 测试通道只编进测试版，正式版里没有。
APP=build/stage/Dive.app; F=(-D DEV)
[ "$1" = release ] && { APP=build/release/Dive.app; F=(); }
# QUICK=1 只为试改动：不优化，编得快。打包和正式测试不用它。
O=(-O); [ -n "$QUICK" ] && [ "$1" != release ] && O=(-Onone -wmo -num-threads 8)
swiftc -swift-version 5 -parse-as-library $O $F -target arm64-apple-macosx26.0 -o build/Dive.new Sources/*.swift
mkdir -p $APP/Contents/MacOS
cp Info.plist $APP/Contents/Info.plist
# 测试版不进程序坞，也不抢前台。
[ "$1" = release ] || plutil -insert LSUIElement -bool true $APP/Contents/Info.plist
mkdir -p $APP/Contents/Resources && cp Icon/Dive.icns $APP/Contents/Resources/Dive.icns
mv -f build/Dive.new $APP/Contents/MacOS/Dive
# 密钥保管程序只在源码变化时重编，否则指纹会变，钥匙串又要弹窗。
K=build/DiveKeeper
if [ ! -x $K ] || [ Keeper/Keeper.swift -nt $K ]; then
  swiftc -O -target arm64-apple-macosx26.0 -o $K Keeper/Keeper.swift
  codesign --force --sign "Dive Local Signing" --identifier local.dive.keeper $K
fi
mkdir -p $APP/Contents/Helpers
cmp -s $K $APP/Contents/Helpers/DiveKeeper || cp $K $APP/Contents/Helpers/DiveKeeper
# 语音识别程序：单独一个进程，没有任何权限，声音从管道进、文字从管道出。运行库是 llama.cpp 官方编译版（见 Listener/NOTICE.md）。
E=build/DiveEars
if [ ! -x $E ] || [ Listener/listener.cpp -nt $E ]; then
  clang++ -std=c++17 -O2 -Wno-deprecated-declarations -target arm64-apple-macosx26.0 -IListener/include -o $E Listener/listener.cpp -LListener/lib -lllama.1 -lmtmd.1 -lggml.1 -lggml-base.1 -Wl,-rpath,@loader_path
fi
mkdir -p $APP/Contents/Helpers/Ears
for f in Listener/lib/*.dylib $E; do t=$APP/Contents/Helpers/Ears/${f:t}; [ $t -nt $f ] || { cp $f $t; codesign --force --sign "Dive Local Signing" --identifier local.dive.ears.${f:t:r} $t; }; done
cp Listener/NOTICE.md $APP/Contents/Resources/语音识别说明.md; cp Listener/LICENSE-llama.cpp Listener/LICENSE-Qwen3-ASR $APP/Contents/Resources/
# 声纹模型（来源和授权见 Models/NOTICE.md）。
mkdir -p $APP/Contents/Resources/Voiceprint && rsync -a --delete Models/ $APP/Contents/Resources/Voiceprint/
# 加固运行时：别的程序不能把代码塞进来借用 Dive 的权限。
codesign --force --sign "Dive Local Signing" --identifier local.dive.agent --options runtime --entitlements Dive.entitlements $APP
codesign --verify --strict $APP
codesign -d -r- $APP 2>&1 | grep designated
