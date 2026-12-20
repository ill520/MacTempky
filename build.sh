#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
stage=$(mktemp -d .build/build.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/ThermoBar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/ThermoBar.iconset"
swiftc -swift-version 5 -parse-as-library -O -whole-module-optimization \
  -target "$(uname -m)-apple-macosx14.0" Sources/ThermoBar/*.swift -o "$app/Contents/MacOS/ThermoBar"
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
swift Tools/Icon.swift "$stage/ThermoBar.iconset"
iconutil -c icns "$stage/ThermoBar.iconset" -o "$app/Contents/Resources/ThermoBar.icns"
codesign --sign - --force --timestamp=none "$app"
codesign --verify --strict "$app"
mkdir -p .build/release
ditto "$app" .build/release/ThermoBar.app
codesign --verify --strict .build/release/ThermoBar.app
echo '已生成 .build/release/ThermoBar.app'
