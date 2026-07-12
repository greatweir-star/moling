# 墨灵 M1.1 可测试版本发布报告

> 版本：0.1.0+2
> 分支：`feat/m1-core-loop`
> 基于：`edc1bd3 feat(M1.1): 可测试版本发布`及本阶段 M1.1-R1 收口改动
> 任务包：`docs/12-M1.1可测试版本一回合开发任务包.md`

## 1. 版本结论

**状态：代码与自动化质量基线阶段性通过，构建/设备证据待补，未合并 main。**

| 维度 | 状态 |
|---|---|
| E03 visible/staged 隔离 | ✅ 代码与自动化回归通过；真实设备和更强的空后续句时序证据待补 |
| E05 DoneEvent 回归 | ✅ 通过 |
| 自动化测试 | ✅ （测试数量见 §4） |
| analyze 0/0/0 | ✅ |
| core 无 Flutter import | ✅ |
| Android APK | ❌ 未执行（本机无 Android SDK，`flutter doctor` 确认；需 CI/构建机） |
| iOS/.app | ❌ 未执行（Xcode 不完整、无 CocoaPods） |
| 真机录屏 | ❌ 未执行（无设备） |
| CI artifact | ❌ 未执行（需 CI runner 环境；已配置 normal/interrupt/memory 构建） |

## 2. 实现变更

### E03：visible/staged 隔离

| 组件 | 变更 |
|---|---|
| `_visibleStrokes` | 只存当前绘制句；首句合成追加到此 |
| `_stagedStrokes` | 已合成但尚未绘制的后续句；打断时清空 |
| `_replyGeneration` | 世代号；`StartReplyAnimation` 和 `_resetReply` 递增；`_synthesizeSentence` 入口捕获 → 完成后比对，不匹配丢弃 |
| `_firstSentenceDone` | 首句完成后置 true；后续句走 staged 路径 |
| `_mergeFirstStagedToVisible` | `SentenceWriteDone` 未打断时合并 staged 首句到 visible |
| `_replyQueue` | 仅存未开始合成的文本；`StopAfterCurrentSentence` 清空 |
| `_executeArchiveTurn` | 入口深拷贝 visible 快照；staged 已清空 |
| `StreamDone pending` | 按 queue/staged job/inflight/cursor 判断，避免提前消费 |

### 品牌与版本

| 文件 | 变更 |
|---|---|
| `pubspec.yaml` | `0.1.0+1` → `0.1.0+2` |
| `AndroidManifest.xml` | `android:label="墨灵"` |
| `Info.plist` | `CFBundleDisplayName="墨灵"` |

### Mock 场景

`MOLING_SCENARIO` 编译参数（`const String.fromEnvironment`）：

| 值 | Mock 事件 |
|---|---|
| （默认） | 一句回复 + Transcript + Done |
| `interrupt` | A/B/C 三句 + Done（供 E03 验证） |
| `memory` | 首轮一句回复 + Done；后续 commit 返回 ShowEvent + DoneEvent |
| `error` | ErrorEvent |

### CI

`.github/workflows/ci.yml`：Flutter→`3.44.5`，`--concurrency=1`，normal/interrupt/memory APK artifact，iOS unsigned .app。

## 3. 文件清单

| 文件 | 变更类型 |
|---|---|
| `app/lib/presentation/session_controller.dart` | 修改 |
| `app/lib/di.dart` | 修改 |
| `app/lib/data/oracle_client/scenario_oracle_client.dart` | 新增 |
| `app/test/presentation/session_controller_test.dart` | 修改 |
| `app/test/data/oracle_client/scenario_test.dart` | 新增 |
| `app/pubspec.yaml` | 修改 |
| `app/android/app/src/main/AndroidManifest.xml` | 修改 |
| `app/ios/Runner/Info.plist` | 修改 |
| `.github/workflows/ci.yml` | 修改 |
| `app/REPORT-M1-core-loop.md` | 更新 |
| `plans/M1-core-loop-delivery.md` | 更新 |
| `docs/08-研发总控台.md` | 更新 |
| `plans/M1.1-test-release-delivery.md` | 新增 |
| `app/REPORT-M1.1-test-release.md` | 新增（本文件） |

## 4. 自动化证据

```text
flutter analyze
No issues found!
exit 0

flutter test test/presentation/session_controller_test.dart --concurrency=1
00:02:00 +24: All tests passed!
exit 0

flutter test test/data/oracle_client/scenario_test.dart --concurrency=1
00:00 +5: All tests passed!
exit 0

flutter test --concurrency=1
02:11 +187: All tests passed!
exit 0

dart tools/check_core_imports.dart
No Flutter imports found in core/.
exit 0
```

以上为 Codex 在当前工作区的独立复跑；构建、CI 和真机证据仍未执行。

## 5. 构建产物

| 产物 | 状态 | 原因 |
|---|---|---|
| moling-0.1.0+2-normal-debug.apk | 未生成 | 无 Android SDK |
| moling-0.1.0+2-interrupt-debug.apk | 未生成 | 无 Android SDK |
| moling-0.1.0+2-memory-debug.apk | 未生成 | 无 Android SDK |
| moling-0.1.0+2-ios-unsigned.zip | 未生成 | Xcode 不完整、无 CocoaPods |

`flutter doctor` 输出：
```
[✗] Android toolchain: Unable to locate Android SDK.
[!] Xcode: installation is incomplete.
    ✗ CocoaPods not installed.
```

## 6. 真机证据

无移动设备可用。Android/iOS/iPad 真机测试均未执行。

## 7. 已知问题

| 级别 | 问题 |
|---|---|
| P1 | Android/iOS 构建需 CI 或构建机补做 |
| P1 | 真机手测和录屏待设备到位 |
| P2 | E03-empty 仍需替换为真实“空后续句合成结果”时序测试 |
| P2 | ScenarioOracleClient 需补 controller/repository 跨轮端到端验收 |
| P2 | CI 需补三个 APK 的 SHA-256 sidecar artifact |
| P2 | 中文 outline 兜底观感（ADR-001） |
| P2 | 无真实模型和服务端联调 |

## 8. 发布建议

代码阶段性结果提交 Codex 复审；设备和构建证据补齐前不得合并 main 或宣布版本发布完成。
