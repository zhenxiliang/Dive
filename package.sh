#!/bin/zsh
# 编出正式版，做成安装包 dist/Dive-版本.dmg（小，识别模型打开后自己下）、dist/Dive-offline-版本.dmg（带着模型）和更新包 dist/Dive-update.zip。加 install 会同时装进“应用程序”。
set -e; cd "${0:A:h}"
./build.sh release
V=$(plutil -extract CFBundleShortVersionString raw Info.plist); A=build/release/Dive.app
$A/Contents/MacOS/Dive --selftest
# 更新包：给已经装好的人用，不带识别模型，应用里点“更新”下的就是它。名字固定，版本看发布页的标签。
mkdir -p dist; U=dist/Dive-update.zip; rm -f $U; ditto -c -k --keepParent $A $U; echo "更新包 $U"
# 安装包有两种：小的不带识别模型，第一次打开时自己下载；离线的带着，给网络不好或者没有网的 Mac。
ID=(--force --sign "Dive Local Signing"); M=qwen3-asr-0.6b; W="$HOME/Library/Application Support/Dive/Ears/$M"; TMP=$(mktemp -d); trap "rm -rf ${(q)TMP}" EXIT
image() {  # 文件夹 安装包
  ln -s /Applications $1/应用程序; cp Icon/Dive.icns $1/.VolumeIcon.icns
  rm -f $2; hdiutil create -quiet -volname "Dive $V" -srcfolder $1 -fs HFS+ -format ULFO $2; codesign $ID $2; hdiutil verify -quiet $2; echo "安装包 $2（$(du -h $2 | cut -f1 | tr -d ' ')）"
}
S=$TMP/small; F=$TMP/offline; E=$F/Dive.app/Contents/Resources/Ears/$M; mkdir -p $S $F; cp -Rc $A $S/Dive.app; cp -Rc $A $F/Dive.app; mkdir -p $E
# 模型文件先对校验值，不对就不打包。
for f in model.gguf mmproj.gguf; do
  sum=$(sed -n "s/.*name: \"$f\".*sum: \"\([0-9a-f]*\)\".*/\1/p" Sources/Listener.swift); [ -n "$sum" ] && [ "$(shasum -a 256 < "$W/$f" | cut -d' ' -f1)" = "$sum" ] || { echo "识别模型 $f 不在，或者和校验值对不上"; exit 1; }
  cp -c "$W/$f" $E/
done
codesign $ID --identifier local.dive.agent --options runtime --entitlements Dive.entitlements $F/Dive.app; codesign --verify --strict --deep $F/Dive.app
image $S dist/Dive-$V.dmg & image $F dist/Dive-offline-$V.dmg & wait
for f in dist/Dive-$V.dmg dist/Dive-offline-$V.dmg; do [ -f $f ] && codesign --verify $f || { echo "$f 没做好"; exit 1; }; done
if [ "$1" = install ]; then
  # 先放到旁边再换过去，中途失败不会留下半个应用。正在运行的旧版不受影响，下次打开就是新的。
  ditto $A /Applications/.Dive.new.app; codesign --verify --strict /Applications/.Dive.new.app
  [ -d /Applications/Dive.app ] && mv /Applications/Dive.app /Applications/.Dive.old.app; mv /Applications/.Dive.new.app /Applications/Dive.app; rm -rf /Applications/.Dive.old.app
  # 编译目录里的那几份不登记，免得启动台里出现好几个 Dive。
  LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister; for x in "$PWD"/build/*/Dive.app; do $LS -u "$x" >/dev/null 2>&1 || true; done
  $LS -f /Applications/Dive.app; echo "已装到 /Applications/Dive.app"
fi
