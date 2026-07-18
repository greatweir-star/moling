#!/bin/bash
# 一次性打通本机 iOS 构建链（Xcode 安装完成后运行）。
#
# 需要管理员权限的三步合并进一个 macOS 原生密码弹窗（osascript），
# 你在弹窗里输入一次密码即可；脚本本身与 Claude 都不接触明文密码。
set -euo pipefail

XCODE=/Applications/Xcode.app
if [ ! -d "$XCODE" ]; then
  echo "✗ 未找到 $XCODE —— 请先在 App Store 完成 Xcode 安装" >&2
  exit 1
fi

echo "→ 切换 developer 目录 + 接受许可 + 首次启动组件（将弹出一次密码框）"
osascript <<OSA
do shell script "xcode-select -s '$XCODE/Contents/Developer' && xcodebuild -license accept && xcodebuild -runFirstLaunch" with administrator privileges
OSA

echo "→ 校验工具链"
xcode-select -p
xcodebuild -version | head -1
pod --version 2>/dev/null || echo "（CocoaPods 由 brew 安装，若缺失请等 brew install cocoapods 完成）"

echo "✓ iOS 工具链就绪"
