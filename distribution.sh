#!/bin/zsh
# The default check is local. Only --submit-to-apple contacts the notary service.
set -euo pipefail
cd "${0:A:h}"
mode=${1:---check}
if (( $# > 1 )) || [[ "$mode" != --check && "$mode" != --submit-to-apple ]]; then
  echo '用法：./distribution.sh [--check | --submit-to-apple]' >&2
  exit 1
fi
for tool in notarytool stapler lipo; do
  xcrun -f "$tool" >/dev/null || { echo "缺少 $tool，请检查 Apple 开发工具。" >&2; exit 2; }
done
identities=$(security find-identity -v -p codesigning |
  awk '/"Developer ID Application: / {print $2}')
identity=${DEVELOPER_ID_SHA1:-}
profile=${NOTARY_PROFILE:-}
if [[ -z "$identities" ]]; then
  echo '缺少有效的 Developer ID Application 证书及私钥。未上传。' >&2
  exit 2
fi
if [[ "$mode" == --check ]]; then
  echo '本地工具和签名身份可用。未验证公证账户，未签名或上传。'
  exit 0
fi
if [[ ${#identity} != 40 || "$identity" == *[^0-9A-F]* ]] ||
   ! grep -Fqx -- "$identity" <<< "$identities"; then
  echo '请用 DEVELOPER_ID_SHA1 指定本机有效分发身份的 40 位大写指纹。' >&2
  exit 2
fi
if [[ -z "$profile" || "$profile" == -* ]]; then
  echo '请用 NOTARY_PROFILE 指定已存入钥匙串的公证配置名。' >&2
  exit 2
fi
umask 077
mkdir -p .build
stage=$(mktemp -d .build/notary.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
# Build from a fresh directory so an old bundle cannot contribute extra files.
mkdir -p "$stage/Sources/MacTempky" "$stage/Tools"
cp build.sh Info.plist "$stage/"
cp Sources/MacTempky/*.swift "$stage/Sources/MacTempky/"
cp Tools/Icon.swift "$stage/Tools/"
"$stage/build.sh" --universal
app="$stage/.build/release/MacTempky.app"
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --deep --strict --all-architectures "$app"
ditto -c -k --keepParent "$app" "$stage/submit.zip"
xcrun notarytool submit "$stage/submit.zip" --keychain-profile "$profile" --wait --output-format json > "$stage/result.json"
if [[ $(plutil -extract status raw "$stage/result.json") != Accepted ]]; then
  echo 'Apple 未接受此版本，请根据提交编号检查公证日志。' >&2
  plutil -extract id raw "$stage/result.json" >&2
  exit 3
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --deep --strict --all-architectures "$app"
spctl --assess --type execute "$app"
if (( $+commands[syspolicy_check] )); then syspolicy_check distribution "$app"; fi
destination=$(mktemp -d .build/distribution.XXXXXXXX)
ditto -c -k --keepParent "$app" "$destination/MacTempky.zip"
echo "已生成 $destination/MacTempky.zip，未公开发布。"
