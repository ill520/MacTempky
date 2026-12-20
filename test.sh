#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
swiftc -swift-version 5 -parse-as-library -Onone -whole-module-optimization -D THERMOBAR_TESTS -target "$(uname -m)-apple-macosx14.0" \
  Sources/ThermoBar/*.swift Tests/ThermoBarTests/*.swift -o .build/ThermoBarTests
.build/ThermoBarTests "$@"
