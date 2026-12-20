#!/bin/zsh
# Cross-compile each deployment target and run only on the installed OS.
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
out=$(mktemp -d .build/compat.XXXXXXXX)
trap 'rm -rf "$out"' EXIT
host=$(sw_vers -productVersion)
sdk=$(xcrun --sdk macosx --show-sdk-version)
echo "Host macOS $host / SDK $sdk / $(uname -m)"
if [[ $(uname -m) != arm64 ]]; then
  echo "Run natively on Apple silicon." >&2
  exit 2
fi
for v in 14 15 26 27; do
  if (( v > ${sdk%%.*} )); then
    echo "SKIP target $v — newer SDK required"
    continue
  fi
  flags=(-swift-version 5 -parse-as-library -whole-module-optimization -Onone -target "arm64-apple-macosx$v.0")
  app="$out/ThermoBar$v"
  swiftc "$flags[@]" Sources/ThermoBar/*.swift -o "$app"
  xcrun vtool -show-build "$app" | awk -v want="$v.0" '
    $1=="platform" && $2=="MACOS" { platform=1 }
    $1=="minos" && $2==want { version=1 }
    END { exit !(platform && version) }'
  codesign --verify --strict "$app"
  echo "PASS target $v build and link"
  if (( v > ${host%%.*} )); then
    echo "SKIP runtime for target $v — host too old"
    continue
  fi
  swiftc "$flags[@]" -D THERMOBAR_TESTS Sources/ThermoBar/*.swift Tests/ThermoBarTests/*.swift -o "$out/tests$v"
  echo "Running on macOS $host (deployment target $v)"
  "$out/tests$v"
done
