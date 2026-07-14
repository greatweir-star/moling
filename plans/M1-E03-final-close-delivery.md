# M1-E03 最终收口交付报告

> 状态：代码与自动化回归阶段性通过；构建、设备和少量时序证据待补
> 分支：`feat/m1-core-loop`
> 前置提交：`edc1bd3 feat(M1.1): 可测试版本发布`

## 1. 结论

**结论：部分完成，允许进入下一阶段复审；不得据此合并 main。**

## 2. 实现说明

### 句子生命周期

```
queued → synthesizing → staged（后续句） 或 visible（当前句）→ drawing → completed
                                              ↕ merge on SentenceWriteDone
                                             cancelled（打断时丢弃）
```

### 核心变更

| 文件 | 变更 |
|---|---|
| `session_controller.dart` | generation/dispose 防护；visible/staged 分流；job 计数处理空结果；打断清理 staged；归档逐笔深拷贝 points |
| `session_controller_test.dart` | E03-A/B/C/C-dispose/D1/D2/N/empty、E05 hit/miss、QA 和 A/B/C marker/fade 断言 |
| `di.dart` | MOLING_SCENARIO 编译参数接入有状态场景客户端 |
| `scenario_oracle_client.dart` | normal/interrupt/memory/error 四场景；memory 按 commit 次数返回 ShowEvent + DoneEvent |
| `pubspec.yaml` | 0.1.0+1 → 0.1.0+2 |
| `AndroidManifest.xml` | label → 墨灵 |
| `Info.plist` | CFBundleDisplayName → 墨灵 |
| `.github/workflows/ci.yml` | Flutter→3.44.5，normal/interrupt/memory APK artifact，iOS unsigned .app |

### 不改

- 状态机 `ArchiveTurn(transcript, reply)` / `StopAfterCurrentSentence` 契约不变
- E05 `_memoryResolvePending` / `_deferredDone` 语义不变
- core 无 Flutter import

## 3. 测试证据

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

## 4. 设备和构建证据

- Android APK：未执行（本机无 Android SDK）
- iOS .app：未执行（本机无 Xcode 签名环境）
- 备注：如实记录，不伪造产物路径

## 5. 变更文件

- `app/lib/presentation/session_controller.dart`
- `app/lib/data/oracle_client/scenario_oracle_client.dart`
- `app/lib/di.dart`
- `app/test/presentation/session_controller_test.dart`
- `app/test/data/oracle_client/scenario_test.dart`
- `.github/workflows/ci.yml`
- `app/REPORT-M1.1-test-release.md`
- 本阶段代码、测试和文档随当前阶段 Git 提交一起保存；不合并 `main`。

## 6. 已知问题（2026-07-14 更新）

- ~~Android 构建需 CI 或真机环境补做~~ → 已关闭：normal/interrupt/memory 三场景
  debug APK 本机构建成功 + SHA-256（`app/build-evidence/apk/README.md`）；
  iOS 构建与真机证据仍缺
- ~~E03-empty 需补真实空后续句合成结果的受控时序测试~~ → 已关闭：
  `_EmptySentenceMarkerEngine` 真实返回空 strokes，E03-empty-mid/tail/interrupt
  三条时序测试全绿
- ~~memory 场景需补 controller/repository 跨轮端到端测试~~ → 已关闭：
  同一 ScenarioOracleClient 实例跨两轮，次轮命中断言 `page.id` 与首轮归档页一致
- 中文走 outline 兜底观感（ADR-001 P2 未关闭；T0.1 返工已完成待人工核对）

## 7. 合并建议

提交 Codex 复审；不得自行合并 main。
