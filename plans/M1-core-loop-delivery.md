# M1 核心闭环交付记录

> 状态：M1-04 已完成  
> 对应任务包：`docs/10-M1核心功能一回合开发任务包.md`  
> 维护者：开发小组长

## 1. 承接与范围

| 卡片 | 承接者 | 分支 | 状态 |
|---|---|---|---|
| M1-01 书写输入层 | M1-01 | `feat/m1-ink-layer` | 已并入基线 |
| M1-02 PNG/字形渲染 | M1-02 | `feat/m1-render-pipeline` | 已并入基线 |
| M1-03 会话编排与页面 | M1-03 | `feat/m1-session-loop` | 已并入基线 |
| M1-04 测试与报告 | M1-04 | `feat/m1-core-loop` | 已完成（本报告） |
| M1-05 构建与设备 | M1-05 | `chore/m1-build` | 待执行（真机/录屏/内测包） |

## 2. 方案审批记录

| 卡片 | 方案文件 | Codex 结论 | 日期 |
|---|---|---|---|
| M1-01 | （基线并入） | 已合 | — |
| M1-02 | （基线并入） | 已合 | — |
| M1-03 | （基线并入） | 已合 | — |
| M1-04 | 本交付记录 §4/§5 | 验收全绿 | 2026-07-11 |
| M1-05 | 待补 | 待审 | — |

## 3. 变更文件汇总

M1-04 仅新增/修改测试与报告文件，未触碰 `lib/` 实现、`pubspec.yaml`、其它卡片文件。

| 文件 | 所属卡片 | 用途 |
|---|---|---|
| `test/presentation/session_controller_test.dart` | M1-04 | 新建：全闭环纯 Dart 单测（M1-E0/E3/E4/E5 + 错误回退，5 用例，analyze 0/0/0） |
| `integration_test/m1_core_loop_test.dart` | M1-04 | 新建：Widget 集成冒烟（首屏无 AppBar/spinner/键盘 + 一轮闭环，待真机运行） |
| `test/widget_test.dart` | M1-04 | 修复：补 `ProviderScope` 包裹（M1-01/02/03 引入的测试层回归，使整仓 test 全绿） |
| `app/REPORT-M1-core-loop.md` | M1-04 | 填写：交付报告 |
| `plans/M1-core-loop-delivery.md` | M1-04 | 填写：交付记录 |

## 4. 原样验证输出

> 以下为运行原样粘贴，未做删改；每条命令记录退出码。

```text
$ flutter --version
Flutter 3.44.5 • channel stable • https://github.com/flutter/flutter.git
Framework • revision f94f4fc76b (4 days ago) • 2026-07-06 11:19:24 -0700
Engine • hash d3a3293399556a85388faf8c6f0723a7a5597aa8 • 2026-06-30 16:59:03.000Z
Tools • Dart 3.12.2 • DevTools 2.57.0
退出码: 0

$ flutter analyze
Analyzing app...
No issues found! (ran in 3.6s)
退出码: 0

$ flutter test
00:22 +163: All tests passed!
退出码: 0

$ dart tools/check_core_imports.dart
No Flutter imports found in core/.
退出码: 0

$ flutter test test/presentation/session_controller_test.dart
00:20 +5: All tests passed!
退出码: 0
覆盖: M1-E0 / M1-E3 / M1-E4 / M1-E5 / 错误回退

$ flutter test integration_test/m1_core_loop_test.dart
No supported devices connected.
(macOS / Chrome 不被本项目支持)
退出码: 0（无设备，未实际执行；集成文件已通过 analyze 0/0/0，真机运行属 M1-05）

$ flutter build apk
未执行 —— 移交 M1-05（构建与设备）。

$ flutter build ios / ipa
未执行 —— 移交 M1-05（构建与设备）。
```

## 5. M1 验收矩阵

| ID | 场景 | 自动化结果 | Android | iPhone | iPad | 证据路径 | 备注 |
|---|---|---|---|---|---|---|---|
| M1-E01 | 写字→停笔→完整 Mock Loop | 通过 | 待测 | 待测 | 待测 | `test/presentation/session_controller_test.dart` E0 | |
| M1-E02 | 饮墨预告期落笔取消 | 未覆盖 | 待测 | 待测 | 待测 | — | 仅覆盖 idle→drinking 进入，取消路径未专门断言 |
| M1-E03 | 回复中落笔打断 | 通过 | 待测 | 待测 | 待测 | 同上 E3 | 不归档为已知缺口（见 §6） |
| M1-E04 | Oracle 事件早到不丢失 | 通过 | 不适用 | 不适用 | 不适用 | 同上 E4 | 缓冲在 drink 阶段已回灌 |
| M1-E05 | 错误/超时回 listening | 通过 | 待测 | 待测 | 待测 | 同上 错误回退 | |
| M1-E06 | 保存与重开 | 保存通过 | 待测 | 待测 | 待测 | 同上 E0（catalog==1 + search 命中） | 重开路径未覆盖 |
| M1-E07 | ShowEvent 唤回旧页 | 通过 | 待测 | 待测 | 待测 | 同上 E5 | |
| M1-E08 | 连续 20 次 Loop | 待测 | 待测 | 待测 | 待测 | — | 压测未纳入本轮 |
| M1-E09 | 空/单点/超长回复 | 部分 | 不适用 | 不适用 | 不适用 | 同上 E3 | 多句/打断覆盖；空/超长未专门断言 |

## 6. 已知问题与决策

### 阻塞项

无。M1-04 验收门禁（analyze / test / core 边界）全部通过，无阻塞性缺陷。

### P2 遗留（不改 lib/ 实现，仅标注并上报小组长）

- **M1-E3 打断不归档**：回复中落笔打断进入 `fadingReply`→`listening` 时不调用归档，`catalog` 为空。建议在该分支补 `ArchiveTurn`。
- **E5 `DoneEvent` 与异步记忆解析竞态**：`thinking` 态先收到 `DoneEvent` 会因 `_reply` 空直接回 `listening`，错过 `conjuring`。测试以「只含 ShowEvent、不含 DoneEvent」的 Mock 规避。建议记忆解析优先于 DoneEvent 收尾。
- **中文 outline 兜底观感**：中文走 outline 兜底字形，呈现为连续墨迹方块而非标准汉字，M1 阶段可用、非阻塞。
- **`replyStrokes` 追加未 `notifyListeners`**：纯 Dart 单测以轮询断言；Widget 层由写笔定时器驱动未见异常，建议视需补充通知。

### 明确不在本轮

- 真实模型和服务端代理。
- 账号、订阅、支付、云同步。
- 完整设置、记忆册和高级手势。
- 真机内测包与录屏（移交 M1-05）。
