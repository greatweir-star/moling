#!/bin/bash
# 本机构建 iPhone/iPad 通用未签名 IPA（iOS 平台 SDK 就绪后运行）。
#
# 产物：未签名 .app + Payload 结构 .ipa（供 Sideloadly/AltStore 以用户
# 自己的 Apple ID 重签后安装到 iPhone/iPad）。同一包 universal 通吃两端。
set -euo pipefail

export LANG=en_US.UTF-8
export PATH="$HOME/.local/flutter/bin:$PATH"
# 本机走 Clash 代理访问外网（CocoaPods CDN / 依赖）。
export HTTP_PROXY=http://127.0.0.1:7897
export HTTPS_PROXY=http://127.0.0.1:7897
export ALL_PROXY=socks5://127.0.0.1:7897

cd "$(dirname "$0")/.."   # app/
VERSION="$(grep '^version:' pubspec.yaml | awk '{print $2}')"
printf '→ build MoLing iOS %s (release, unsigned)\n' "${VERSION}"

flutter build ios --release --no-codesign

APP="build/ios/iphoneos/Runner.app"
[ -d "${APP}" ] || { echo "missing ${APP}" >&2; exit 1; }

OUT="${HOME}/Desktop"
IPA="${OUT}/moling-${VERSION}-unsigned.ipa"
STAGE="$(mktemp -d)"
mkdir "${STAGE}/Payload"
cp -R "${APP}" "${STAGE}/Payload/"
( cd "${STAGE}" && zip -qr "${IPA}" Payload )
rm -rf "${STAGE}"

shasum -a 256 "${IPA}" | tee "${IPA}.sha256"
printf 'done: %s\n' "${IPA}"
