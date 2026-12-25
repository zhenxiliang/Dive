#!/bin/zsh
# 编出正式版，做成安装包 dist/Dive-版本.dmg（带识别模型）和更新包 dist/Dive-update.zip（不带）。加 install 会同时装进“应用程序”。
set -e; cd "${0:A:h}"
./build.sh release
V=$(plutil -extract CFBundleShortVersionString raw Info.plist); A=build/release/Dive.app
$A/Contents/MacOS/Dive --selftest
# 更新包：给已经装好的人用，不带识别模型，应用里点“更新”下的就是它。名字固定，版本看发布页的标签。
mkdir -p dist; U=dist/Dive-update.zip; rm -f $U; ditto -c -k --keepParent $A $U; echo "更新包 $U"
# 安装包：带着千问识别模型，装好就能用。模型文件先对校验值，不对就不打包。
M=qwen3-asr-0.6b; W="$HOME/Library/Application Support/Dive/Ears/$M"; T=$(mktemp -d); cp -Rc $A $T/Dive.app; E=$T/Dive.app/Contents/Resources/Ears/$M; mkdir -p $E
for f in model.gguf mmproj.gguf; do
  sum=$(sed -n "s/.*name: \"$f\".*sum: \"\([0-9a-f]*\)\".*/\1/p" Sources/Listener.swift); [ -n "$sum" ] && [ "$(shasum -a 256 < "$W/$f" | cut -d' ' -f1)" = "$sum" ] || { echo "识别模型 $f 不在，或者和校验值对不上"; exit 1; }
  cp -c "$W/$f" $E/
done
codesign --force --sign "Dive Local Signing" --identifier local.dive.agent --options runtime --entitlements Dive.entitlements $T/Dive.app; codesign --verify --strict --deep $T/Dive.app
ln -s /Applications $T/应用程序; cp Icon/Dive.icns $T/.VolumeIcon.icns
rm -f dist/Dive-$V.dmg; hdiutil create -quiet -volname "Dive $V" -srcfolder $T -fs HFS+ -format ULFO dist/Dive-$V.dmg; rm -rf $T
codesign --force --sign "Dive Local Signing" dist/Dive-$V.dmg; hdiutil verify -quiet dist/Dive-$V.dmg; echo "安装包 dist/Dive-$V.dmg"
if [ "$1" = install ]; then
  # 先放到旁边再换过去，中途失败不会留下半个应用。正在运行的旧版不受影响，下次打开就是新的。
  ditto $A /Applications/.Dive.new.app; codesign --verify --strict /Applications/.Dive.new.app
  [ -d /Applications/Dive.app ] && mv /Applications/Dive.app /Applications/.Dive.old.app; mv /Applications/.Dive.new.app /Applications/Dive.app; rm -rf /Applications/.Dive.old.app
  # 编译目录里的那几份不登记，免得启动台里出现好几个 Dive。
  LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister; for x in "$PWD"/build/*/Dive.app; do $LS -u "$x" >/dev/null 2>&1 || true; done
  $LS -f /Applications/Dive.app; echo "已装到 /Applications/Dive.app"
fi
