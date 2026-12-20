#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
stage=$(mktemp -d .build/build.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/MacTempky.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/MacTempky.iconset"
swiftc -swift-version 5 -parse-as-library -O -whole-module-optimization \
  -target "$(uname -m)-apple-macosx14.0" Sources/MacTempky/*.swift -o "$app/Contents/MacOS/MacTempky"
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
swift Tools/Icon.swift "$stage/MacTempky.iconset"
iconutil -c icns "$stage/MacTempky.iconset" -o "$app/Contents/Resources/MacTempky.icns"
codesign --sign - --force --timestamp=none "$app"
codesign --verify --strict "$app"
mkdir -p .build/release
ditto "$app" .build/release/MacTempky.app
codesign --verify --strict .build/release/MacTempky.app
echo '已生成 .build/release/MacTempky.app'
