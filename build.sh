#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
stage=$(mktemp -d .build/build.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/MacTempky.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/MacTempky.iconset"
architectures=("$(uname -m)")
if [[ $# == 1 && $1 == --universal ]]; then
  architectures=(arm64 x86_64)
elif (( $# )); then
  echo '用法：./build.sh [--universal]' >&2
  exit 2
fi
parts=()
for cpu in "${architectures[@]}"; do
  swiftc -swift-version 5 -parse-as-library -O -whole-module-optimization \
    -target "$cpu-apple-macosx14.0" Sources/MacTempky/*.swift -o "$stage/$cpu"
  parts+=("$stage/$cpu")
done
binary="$app/Contents/MacOS/MacTempky"
if (( ${#parts} == 1 )); then
  mv "$parts[1]" "$binary"
else
  xcrun lipo -create "${parts[@]}" -output "$binary"
fi
for cpu in "${architectures[@]}"; do
  xcrun lipo "$binary" -verify_arch "$cpu"
done
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
swift Tools/Icon.swift "$stage/MacTempky.iconset"
iconutil -c icns "$stage/MacTempky.iconset" -o "$app/Contents/Resources/MacTempky.icns"
codesign --sign - --force --options runtime --timestamp=none "$app"
codesign --verify --strict "$app"
mkdir -p .build/release
ditto "$app" .build/release/MacTempky.app
codesign --verify --strict .build/release/MacTempky.app
echo '已生成 .build/release/MacTempky.app'
