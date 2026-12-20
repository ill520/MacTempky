#!/bin/zsh
# Cross-compile each deployment target and run only on the installed OS.
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
out=$(mktemp -d .build/compat.XXXXXXXX)
trap 'rm -rf "$out"' EXIT
host=$(sw_vers -productVersion)
sdk=$(xcrun --show-sdk-version)
echo "Host macOS $host / SDK $sdk / $(uname -m)"
for cpu in arm64 x86_64; do
  for v in 14 15 26 27; do
    if [[ $cpu == x86_64 && $v == 27 ]]; then continue; fi
    if (( v > ${sdk%%.*} )); then
      echo "SKIP $cpu target $v — newer SDK required"
      continue
    fi
    flags=(-swift-version 5 -parse-as-library -whole-module-optimization -Onone -target "$cpu-apple-macosx$v.0")
    app="$out/MacTempky-$cpu-$v"
    swiftc "$flags[@]" Sources/MacTempky/*.swift -o "$app"
    xcrun lipo "$app" -verify_arch "$cpu"
    xcrun vtool -show-build "$app" | awk -v want="$v.0" '
      $1=="platform" && $2=="MACOS" { platform=1 }
      $1=="minos" && $2==want { version=1 }
      END { exit !(platform && version) }'
    codesign --force --sign - --timestamp=none --options runtime "$app"
    codesign --verify --strict "$app"
    echo "PASS $cpu target $v build and link"
    if [[ $cpu != $(uname -m) ]]; then
      echo "SKIP $cpu runtime for target $v — different host architecture"
      continue
    fi
    if (( v > ${host%%.*} )); then
      echo "SKIP runtime for target $v — host too old"
      continue
    fi
    swiftc "$flags[@]" -D MACTEMPKY_TESTS Sources/MacTempky/*.swift Tests/MacTempkyTests/*.swift -o "$out/tests$v"
    echo "Running on macOS $host (deployment target $v)"
    "$out/tests$v"
  done
done
