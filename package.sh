#!/bin/zsh
# 编出正式版，做成安装包 dist/Dive-版本.dmg。加 install 会同时装进“应用程序”。
set -e; cd "${0:A:h}"
./build.sh release
V=$(plutil -extract CFBundleShortVersionString raw Info.plist); A=build/release/Dive.app
$A/Contents/MacOS/Dive --selftest
T=$(mktemp -d); mkdir -p dist; ditto $A $T/Dive.app; ln -s /Applications $T/应用程序; cp Icon/Dive.icns $T/.VolumeIcon.icns
rm -f dist/Dive-$V.dmg; hdiutil create -quiet -volname "Dive $V" -srcfolder $T -fs HFS+ -format UDZO dist/Dive-$V.dmg; rm -rf $T
codesign --force --sign "Dive Local Signing" dist/Dive-$V.dmg; hdiutil verify -quiet dist/Dive-$V.dmg; echo "安装包 dist/Dive-$V.dmg"
if [ "$1" = install ]; then
  # 先放到旁边再换过去，中途失败不会留下半个应用。正在运行的旧版不受影响，下次打开就是新的。
  ditto $A /Applications/.Dive.new.app; codesign --verify --strict /Applications/.Dive.new.app
  [ -d /Applications/Dive.app ] && mv /Applications/Dive.app /Applications/.Dive.old.app; mv /Applications/.Dive.new.app /Applications/Dive.app; rm -rf /Applications/.Dive.old.app
  # 编译目录里的那几份不登记，免得启动台里出现好几个 Dive。
  LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister; for x in "$PWD"/build/*/Dive.app; do $LS -u "$x" >/dev/null 2>&1 || true; done
  $LS -f /Applications/Dive.app; echo "已装到 /Applications/Dive.app"
fi
