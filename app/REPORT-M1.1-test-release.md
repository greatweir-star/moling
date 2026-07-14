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

## 5. 构建产物（2026-07-14 更新：Android 三场景本机构建成功）

| 产物 | 状态 | 说明 |
|---|---|---|
| moling-0.1.0+2-normal-debug.apk | ✅ 已生成 | 170,061,561 B，SHA-256 见证据 README |
| moling-0.1.0+2-interrupt-debug.apk | ✅ 已生成 | 187,574,761 B，SHA-256 见证据 README |
| moling-0.1.0+2-memory-debug.apk | ✅ 已生成 | 187,574,761 B，SHA-256 见证据 README |
| moling-0.1.0+2-ios-unsigned.zip | ❌ 未生成 | Xcode 不完整、无 CocoaPods |

构建环境：OpenJDK 17（Homebrew）+ Android SDK（`~/.local/android-sdk`），
与 `app/build-evidence/README.md` 既有 APK 启动证据同环境。三个 APK 的
完整 SHA-256、大小与构建输出（verbatim）见
`app/build-evidence/apk/README.md`；APK 二进制不入 git，`.sha256` 入库。

## 6. 真机证据

无移动设备可用。Android/iOS/iPad 真机测试均未执行。

## 7. 已知问题（2026-07-14 更新）

| 级别 | 问题 | 状态 |
|---|---|---|
| P1 | ~~Android 构建需 CI 或构建机补做~~ | ✅ 已关闭：三场景 debug APK 本机构建成功 + SHA-256 |
| P1 | iOS 构建需 Xcode/CocoaPods 环境或 CI | 未关闭 |
| P1 | 真机手测和录屏待设备到位 | 未关闭 |
| P2 | ~~E03-empty 仍需替换为真实“空后续句合成结果”时序测试~~ | ✅ 已关闭：E03-empty-mid/tail/interrupt 三条（受控引擎真实返回空 strokes） |
| P2 | ~~ScenarioOracleClient 需补 controller/repository 跨轮端到端验收~~ | ✅ 已关闭：memory 跨轮集成 2 条（命中断言 page.id 一致 + 未命中降级） |
| P2 | ~~CI 需补三个 APK 的 SHA-256 sidecar artifact~~ | ✅ 已关闭：ci.yml 三个 job 生成并上传 .sha256 |
| P2 | 中文 outline 兜底观感（ADR-001） | 推进中：T0.1 返工已完成（坐标系/排版/缺字显式化/逐句 SVG），待总架构师 5 句人工核对后关闭 ADR-001 |
| P2 | 无真实模型和服务端联调 | 部分推进：DeepSeek 直连已接入（2026-07-13），服务端代理未建 |

### 2026-07-14 复跑（verbatim）

```text
flutter analyze
No issues found!
exit 0

flutter test test/presentation/session_controller_test.dart --concurrency=1
02:27 +28: All tests passed!

flutter test --concurrency=1
02:42 +212: All tests passed!

dart tools/check_core_imports.dart
No Flutter imports found in core/.
```

## 8. 发布建议

代码阶段性结果提交 Codex 复审；设备和构建证据补齐前不得合并 main 或宣布版本发布完成。
