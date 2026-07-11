# M1-E03 最终收口交付报告

> 状态：待测试完成
> 分支：`feat/m1-core-loop`
> 前置提交：`7e24acb fix(M1): E03打断归档 + E05 DoneEvent挂起修复`

## 1. 结论

（测试完成后填写：通过/部分完成/返工）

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
| `session_controller.dart` | +_replyGeneration / +_firstSentenceDone / +_stagedStrokes / +_stagedDurations / +_stagedSentenceEnds；_synthesizeSentence generation 捕获+visible/staged 分流；_onWriteTick 合并 staged→visible；StopAfterCurrentSentence 清 staged+bump generation；_executeArchiveTurn 入口深拷贝 visible；_resetReply 清 staged+bump gen |
| `session_controller_test.dart` | 新增 E03-A/B/C/C-dispose/D/N + E05-R-hit/miss + M1-QA-02/03/04/05（共12+条） |
| `di.dart` | MOLING_SCENARIO 编译参数支持 normal/interrupt/memory/error 四场景 |
| `pubspec.yaml` | 0.1.0+1 → 0.1.0+2 |
| `AndroidManifest.xml` | label → 墨灵 |
| `Info.plist` | CFBundleDisplayName → 墨灵 |
| `.github/workflows/ci.yml` | Flutter→3.44.5，normal+interrupt APK artifact，iOS unsigned .app |

### 不改

- 状态机 `ArchiveTurn(transcript, reply)` / `StopAfterCurrentSentence` 契约不变
- E05 `_memoryResolvePending` / `_deferredDone` 语义不变
- core 无 Flutter import

## 3. 测试证据

（测试完成后逐条粘贴输出）

## 4. 设备和构建证据

- Android APK：未执行（本机无 Android SDK）  
- iOS .app：未执行（本机无 Xcode 签名环境）
- 备注：如实记录，不伪造产物路径

## 5. 变更文件

（测试完成后填写完整 commit 信息）

## 6. 已知问题

- 中文走 outline 兜底观感（ADR-001 P2 未关闭）
- Android/iOS 构建需 CI 或真机环境补做

## 7. 合并建议

提交 Codex 复审，不得自行合并 main。
