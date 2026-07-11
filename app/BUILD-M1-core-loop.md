# 构建与设备交付证据 — M1 核心闭环 (M1-05)

- **开发智能体**: M1-05（构建与设备交付证据）
- **分支**: `feat/m1-core-loop`
- **构建命令 SDK**: `~/.local/flutter/bin/flutter` (Flutter 3.44.5, channel stable)
- **日期**: 2026-07-11
- **执行结论**: 移动端构建配置已核对并修正为 `com.moling.app`；但**当前环境无 Android SDK / Xcode，APK 与 iOS 构建均真实失败**，未伪造任何产物或录屏。

---

## 1. 构建配置核对结论

| 项 | 修改前 | 修改后 | 结论 |
|----|--------|--------|------|
| `pubspec.yaml` `name` | `moling_app` | 未改（仅核对） | 合理 |
| `pubspec.yaml` `version` | `0.1.0+1` | 未改（非 `0.0.0+0`，内测可接受） | 合理 |
| Android `namespace` | `dev.moling.moling_app` | `com.moling.app` | **已修正** |
| Android `applicationId` | `dev.moling.moling_app` | `com.moling.app` | **已修正** |
| Android `minSdk` | `flutter.minSdkVersion`（→21） | 未改 | ≥21 ✓ |
| Android `compileSdk` | `flutter.compileSdkVersion`（→35） | 未改 | 推荐值 ✓ |
| Android `targetSdk` | `flutter.targetSdkVersion`（→35） | 未改 | 推荐值 ✓ |
| AndroidManifest 权限 | 无 INTERNET / 无危险权限 | 未改 | 合理，无需删改 |
| iOS `PRODUCT_BUNDLE_IDENTIFIER` | `dev.moling.molingApp` | `com.moling.app` | **已修正** |
| iOS `CFBundleShortVersionString` | `$(FLUTTER_BUILD_NAME)` | 未改（解析自 pubspec → `0.1.0`） | 对齐 ✓ |
| iOS `CFBundleVersion` | `$(FLUTTER_BUILD_NUMBER)` | 未改（解析自 pubspec → `1`） | 对齐 ✓ |

> 说明：Android 的 `minSdk/compileSdk/targetSdk` 采用 `flutter.*` 占位（由 Flutter 3.44.5 的 `compileSdkVersion=35`、`minSdkVersion=21`、`targetSdkVersion=35` 解析），符合推荐值，故未硬编码。iOS 测试 target 的 `PRODUCT_BUNDLE_IDENTIFIER` 由 `dev.moling.molingApp.RunnerTests` 同步派生为 `com.moling.app.RunnerTests`，保持与主 target 一致。

---

## 2. 依赖获取

```bash
~/.local/flutter/bin/flutter pub get --offline
```

**结果**: 成功（exit 0）。依赖从本地缓存解析，无需联网。

```
Resolving dependencies...
Got dependencies!
7 packages have newer versions incompatible with dependency constraints.
```

---

## 3. `flutter build apk --debug`（独占）

### 3.1 原样输出（含退出码）

```text
Resolving dependencies...
Downloading packages...
  _fe_analyzer_shared 85.0.0 (104.0.0 available)
  analyzer 7.6.0 (14.0.0 available)
  analyzer_plugin 0.13.4 (0.14.13 available)
  cli_util 0.4.2 (0.5.1 available)
  custom_lint 0.7.6 (0.8.1 available)
  custom_lint_core 0.7.5 (0.8.2 available)
  custom_lint_visitor 1.0.0+7.7.0 (1.0.0+9.0.0 available)
  dart_style 3.1.1 (3.1.12 available)
  flutter_riverpod 2.6.1 (3.3.2 available)
  go_router 14.8.1 (17.3.0 available)
  matcher 0.12.19 (0.12.20 available)
  meta 1.18.0 (1.19.0 available)
  package_config 2.2.0 (3.0.0 available)
  riverpod 2.6.1 (3.3.2 available)
  test_api 0.7.11 (0.7.13 available)
  vector_math 2.2.0 (2.4.0 available)
  very_good_analysis 7.0.0 (10.3.0 available)
Got dependencies!
17 packages have newer versions incompatible with dependency constraints.
Try `flutter pub outdated` for more information.
[!] No Android SDK found. Try setting the ANDROID_HOME environment variable.
```

**退出码**: `1`（失败）

### 3.2 APK 产物

- **预期路径**: `build/app/outputs/flutter-apk/app-debug.apk`
- **实际结果**: **未产出**（构建在依赖解析后即因缺少 Android SDK 中止，`ls build/app/outputs/flutter-apk/app-debug.apk` → `No such file or directory`）
- **APK 大小**: 不适用（无产物）

### 3.3 失败根因（环境，非配置/代码）

- `ANDROID_HOME` / `ANDROID_SDK_ROOT` 均为空；
- `~/Library/Android/sdk` 不存在；
- `flutter doctor` 报告 `Unable to locate Android SDK`。

---

## 4. `flutter build ios --no-codesign`（兜底尝试）

按任务卡建议，额外尝试 iOS 构建以确认可行边界。

### 4.1 原样输出（含退出码）

```text
Resolving dependencies...
Got dependencies!
17 packages have newer versions incompatible with dependency constraints.
Try `flutter pub outdated` for more information.
Warning: Building for device with codesigning disabled. You will have to manually codesign before deploying to device.
Application not configured for iOS
```

**退出码**: `1`（失败）

### 4.2 失败根因（环境）

- 本机仅安装 `CommandLineTools`，**未安装 Xcode**（`xcodebuild -version` → `requires Xcode, but active developer directory ... is a command line tools instance`）；
- `CocoaPods`（`pod`）未安装；
- 故 `flutter build ios` 报 `Application not configured for iOS`。

---

## 5. 设备清单（`flutter devices`）

```text
Found 2 connected devices:
  macOS (desktop) • macos  • darwin-arm64   • macOS 26.5.1 25F80 darwin-arm64
  Chrome (web)    • chrome • web-javascript • Google Chrome 149.0.7827.201

Checking for wireless devices...
No wireless devices were found.
```

- **可用设备**: 仅 `macOS (desktop)` 与 `Chrome (web)`；均**非**安卓/iOS 移动目标。

### 5.1 模拟器（`flutter emulators`）

```text
Unable to find any emulator sources. Please ensure you have some
Android AVD images or an iOS Simulator available.
```

- **无任何安卓 AVD 或 iOS 模拟器**。

---

## 6. 录屏（设备交付证据）状态

**未执行。**

- **原因**: 当前环境无可受支持的移动设备（无安卓/iOS 真机或模拟器），且 APK/iOS 构建均因缺少 Android SDK / Xcode 而失败，无法生成可安装产物，故**无法生成 APK 真机安装与录屏证据**。
- **未伪造任何录屏路径或安装截图**。

---

## 7. 后续在 CI / 真机执行建议命令

当环境具备 Android SDK（及可选 Xcode）时，按以下顺序复现与交付：

```bash
# 1) 获取依赖（优先离线）
cd /Users/a1-6/projects/moling/app
~/.local/flutter/bin/flutter pub get --offline

# 2) 构建 release APK（独占运行，勿并行其它 flutter 命令）
~/.local/flutter/bin/flutter build apk --release

# 3) 连接安卓真机 / 启动 AVD 后安装
adb install -r build/app/outputs/flutter-apk/app-release.apk

# 4) 录屏（设备端）
adb shell screenrecord /sdcard/moling_m1.mp4
#   （停止录制后 pull 到本地：adb pull /sdcard/moling_m1.mp4 .）
#   或使用系统录屏工具，产物路径按实测记录。

# 5)（可选）iOS 真机/模拟器
#    需先安装 Xcode + CocoaPods，再：
~/.local/flutter/bin/flutter build ios --release
#    或模拟器：flutter run -d apple_simulator_id
```

预期成功产物：`build/app/outputs/flutter-apk/app-release.apk`（及对应录屏文件）。

---

## 8. `flutter analyze` 校验

为确认本次仅改构建配置未破坏仓库，运行：

```bash
~/.local/flutter/bin/flutter analyze
# → Analyzing app... No issues found! (ran in 3.5s)
```

仓库 Dart 边界保持 0/0/0（与 M1-04 验收一致）。

---

## 9. 已知问题 / 环境限制

1. **无 Android SDK**: 本机未安装 Android SDK/NDK，导致所有安卓构建（`build apk`）失败。
2. **无 Xcode / CocoaPods**: 导致 iOS 构建（`build ios`）失败。
3. **无移动设备/模拟器**: 无法安装 APK 或进行真机录屏，移动端交付证据（§6）缺项，需在 CI 或带 SDK 的真机环境补齐。
4. **配置已就绪**: 上述限制均为环境层面；构建配置（Application ID `com.moling.app`、`minSdk=21`、`compileSdk/targetSdk=35`、iOS Bundle ID 对齐）已核对并修正，待环境具备即可成功构建。

---

## 10. 提交文件清单（M1-05 实际改动/新建）

| 文件 | 变更类型 | 说明 |
|------|----------|------|
| `android/app/build.gradle.kts` | 修改 | `namespace`/`applicationId` → `com.moling.app` |
| `ios/Runner.xcodeproj/project.pbxproj` | 修改 | `PRODUCT_BUNDLE_IDENTIFIER` → `com.moling.app` |
| `app/BUILD-M1-core-loop.md` | 新建 | 本证据文档 |

> 未改动 `lib/`、`pubspec.yaml` 依赖项、AndroidManifest 权限、iOS `Info.plist`。
