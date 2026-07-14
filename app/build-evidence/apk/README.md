# 三场景 APK 构建证据（2026-07-14 本机构建）

## 环境

- Flutter 3.44.5 / Dart 3.12.2（`~/.local/flutter`，权威 SDK）
- JAVA_HOME=/opt/homebrew/opt/openjdk@17（OpenJDK 17）
- ANDROID_HOME=/Users/a1-6/.local/android-sdk
- 构建命令：`flutter build apk --debug --dart-define=MOLING_SCENARIO=<scenario>`

## 产物与 SHA-256

| 产物 | 大小 | SHA-256 |
|---|---|---|
| moling-0.1.0+2-normal-debug.apk | 170,061,561 B | `7105245f1aab4104bd43ff2444ca64af3c958ea33f16fac2ed3f5f7354bb3065` |
| moling-0.1.0+2-interrupt-debug.apk | 187,574,761 B | `a669d378c64f4b6ed389f92f208ec353f96111dac7b73e692c614509489abdeb` |
| moling-0.1.0+2-memory-debug.apk | 187,574,761 B | `292731a5800447dbbf3e9e5e12d44f0d4cca30489bf0582f153781f1c7ea7acc` |

构建输出（verbatim，三场景均成功）：

```text
=== BUILD normal ===
Running Gradle task 'assembleDebug'...                             46.7s
✓ Built build/app/outputs/flutter-apk/app-debug.apk
=== BUILD interrupt ===
Running Gradle task 'assembleDebug'...                             13.6s
✓ Built build/app/outputs/flutter-apk/app-debug.apk
=== BUILD memory ===
Running Gradle task 'assembleDebug'...                             13.3s
✓ Built build/app/outputs/flutter-apk/app-debug.apk
```

> 注意：APK 二进制不入 git（.gitignore 已排除），仅 `.sha256` 与本 README
> 入库。本地重建后用 `shasum -a 256 -c <file>.sha256` 核对。
> interrupt 与 memory 大小相同（仅一个 dart-define 字符串常量之差），
> SHA-256 不同，确为两个不同产物。

## 待补

- CI runner 上的 artifact 构建（工作流已配置 normal/interrupt/memory + .sha256 sidecar）
- 真机安装与核心流程录屏（Android/iPhone/iPad，无设备暂缺）
