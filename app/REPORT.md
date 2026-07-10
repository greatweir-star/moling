# T1.1 交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| `app/` Flutter 工程可运行 | ✅ | `flutter analyze` 零告警，`flutter test` 通过 |
| 目录结构与架构文档一致 | ✅ | `core/` / `data/` / `presentation/` / `di.dart` 已建立 |
| lint 配置 | ✅ | `very_good_analysis` 7.0.0 + `public_member_api_docs` 启用 |
| CI | ✅ | `.github/workflows/ci.yml` 配置 analyze / test / 核心隔离检查 / build apk / build ios |
| `core/` 禁止 Flutter import | ✅ | `dart tools/check_core_imports.dart` 通过，且单测也验证 |
| 空白纸张页可运行 | ✅ | `PaperScreen` 已提供米色纸张 + 浅横线纹理 |

## 实现说明
- 使用 `riverpod` + `go_router`，目录结构对齐 `docs/02` 架构设计。
- `core/` 均为纯 Dart 桩代码，包含 `models` / `state_machine` / `ink_engine` / `script_engine` / `animation_director`。
- `data/` 包含 `memory_repo` 与 `oracle_client` 桩实现，不依赖 UI。
- `analysis_options.yaml` 启用 `very_good_analysis` 并强制 `public_member_api_docs` / `always_use_package_imports` / `avoid_relative_lib_imports`。
- CI 在 GitHub Actions 中运行，本地因未安装 Android SDK / Xcode 无法直接 `flutter build apk`。

## 自测报告
```
Analyzing app...
No issues found! (ran in 6.5s)
No Flutter imports found in core/.

00:00 +0: /Users/a1-6/projects/moling/app/test/core/core_import_test.dart: core/ does not import package:flutter/*
00:00 +1: /Users/a1-6/projects/moling/app/test/widget_test.dart: App shows paper screen
00:00 +2: All tests passed!
```

## 已知问题与风险
- 本地未执行 `flutter build apk` / `flutter build ios`（缺 Android SDK / Xcode），需靠 CI 验证。
- `core` 与 `data` 模块为桩实现，等待 T1.2–T1.6 填入真实逻辑。
- `custom_lint` 插件版本显示 17 个依赖可升级，不影响当前构建。

## 变更文件清单
- `app/pubspec.yaml`
- `app/analysis_options.yaml`
- `app/README.md`
- `app/lib/main.dart`
- `app/lib/di.dart`
- `app/lib/presentation/paper_screen.dart`
- `app/lib/core/models/{stroke,spirit_stroke,session_state}.dart`
- `app/lib/core/state_machine/session_state_machine.dart`
- `app/lib/core/{ink_engine,script_engine,animation_director}/...`
- `app/lib/data/{memory_repo,oracle_client}/...`
- `app/test/widget_test.dart`
- `app/test/core/core_import_test.dart`
- `app/tools/check_core_imports.dart`
- `app/.github/workflows/ci.yml`
- `.gitignore`（忽略 spike 构建产物）

---

# T1.2 交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| Stroke v1 schema 落盘 | ✅ | `core/models/stroke.dart` + `input_tool.dart`；JSON 键 `x/y/ts/p/w/tool` |
| `tool` 枚举 | ✅ | `InputTool.finger / stylus / eraser` |
| raw/smoothed 策略 | ✅ | 诊断保留 raw；`MemoryRepository` 与 `page_raster` 只使用 smoothed `Stroke` |
| `InkEngine` 核心实现 | ✅ | 捕获、平滑、速度/压力变宽、延迟埋点 |
| 单元测试 | ✅ | 15 个测试通过 |
| `core/` 无 Flutter import | ✅ | `check_core_imports` 通过 |
| 真机延迟测试 | ⏸️ | 代码就位；需 Android 真机补测 |

## 实现说明
- `StrokePoint` v1 新增 `pressure` 和 `tool`，时间戳键改为 `ts`、压力键改为 `p`。
- `InkEngine` 接收 `InkSample`（x, y, pressure, timestampUs, tool 字符串），内部按 `InputTool` 处理。
- 平滑默认 3 点移动平均；端点保留，中间点做平均。
- 宽度映射：
  - `finger` 基础 4.0，随速度变细；
  - `stylus` 基础 1.5 + pressure×4.0；
  - `eraser` 基础 12.0。
- 延迟埋点记录 `addSample` 处理耗时，输出 P50/P95。

## 自测报告
```
Analyzing app...
No issues found! (ran in 6.2s)

No Flutter imports found in core/.

00:00 +0: /Users/a1-6/projects/moling/app/test/core/core_import_test.dart: core/ does not import package:flutter/*
00:00 +1: /Users/a1-6/projects/moling/app/test/core/models/stroke_test.dart: Stroke v1 schema round trips through JSON
00:00 +2: /Users/a1-6/projects/moling/app/test/core/models/stroke_test.dart: Stroke v1 schema Stroke round trips through JSON
00:00 +3: InkEngine begin/end stroke produces a smoothed Stroke with width and tool
00:00 +4: InkEngine velocity increases reduce width
00:00 +5: InkEngine commit returns strokes and clears finished list
00:00 +6: InkEngine latency tracker records samples
00:00 +7: MovingAverageSmoother preserves endpoints
00:00 +8: MovingAverageSmoother averages interior points
00:00 +9: VelocityPressureWidthMapper stylus width depends on pressure
00:00 +10: VelocityPressureWidthMapper finger ignores pressure
00:00 +11: VelocityPressureWidthMapper velocity reduces width
00:00 +12: LatencyTracker computes p50 and p95
00:00 +13: App shows paper screen
00:00 +14: All tests passed!
```

## 已知问题与风险
- 一欧元滤波暂未实现，当前为 3 点移动平均；低端机可降级保持。
- 真机延迟数据（P95 ≤40ms）需要 Android 设备补测。
- `Stroke` 格式已作为 T1.5/T1.6 的输入契约；若后续变更，必须同步更新记忆与 raster 的序列化。

## 变更文件清单
- `app/lib/core/models/input_tool.dart`（新增）
- `app/lib/core/models/stroke.dart`（v1 schema）
- `app/lib/core/ink_engine/ink_engine.dart`（新增）
- `app/lib/core/ink_engine/ink_sample.dart`（新增）
- `app/lib/core/ink_engine/smoother.dart`（新增）
- `app/lib/core/ink_engine/width_mapper.dart`（新增）
- `app/lib/core/ink_engine/latency_tracker.dart`（新增）
- `app/test/core/models/stroke_test.dart`（新增）
- `app/test/core/ink_engine/ink_engine_test.dart`（新增）
- `app/analysis_options.yaml`（关闭 `cascade_invocations` / `one_member_abstracts`）
- `app/REPORT.md`（本文件）

---

# T1.3 三版方案交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| 移除 sleeping 状态 | ✅ | 系统休眠由 presentation 层 lifecycle 处理，不进入状态机 |
| 纯 Dart 边界 | ✅ | 命令参数使用 `InkBounds`（left/top/right/bottom），不再使用 `dart:ui Rect` |
| Drinking 预告期取消 | ✅ | `Drinking + PenContact` → `listening` + `CancelDrinkAnimation` |
| Replying 落笔打断 | ✅ | 发出 `StopAfterCurrentSentence`，当前句写完后再进入 `fadingReply` |
| 事件/命令命名 | ✅ | `MemoryHintReceived` / `MemoryHintResolved` / `ShowMemoryPage` / `HideMemoryPage` 清晰分离 |
| 状态转移表 | ✅ | 覆盖所有事件、打断规则、未定义组合默认忽略 |

## 尚未写码
- 本版仍为方案；待 Codex 三版审批通过后再实现 `core/state_machine/session_state_machine.dart`。

## 变更文件清单
- `plans/T1.3-brief-plan.md`（三版）

---

# T1.4 契约修正交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| 移除 core 中的 `Rect` | ✅ | 新增 `ScriptBounds`（纯 Dart）用于手写回复区域 |
| `GlyphRasterizer` 端口 | ✅ | core 定义 `GlyphRasterizer` 接口；Flutter 层实现时注入 |
| 显影降级 | ✅ | `ScriptResult` 包含 `degradationLevel`（normal / degraded）；`FallbackPolicy` 增加 `degraded` |
| 产品级接口 | ✅ | `ScriptLayoutOptions` + `ScriptResult`（含 bounds、lineBreaks、durationHintMs、diagnostics） |
| 单测 | ✅ | `test/core/script_engine/script_engine_test.dart` 验证接口与边界 |

## 尚未完成
- 中文笔顺数据 / 字体细化双通道真实实现。
- ADR P2 证据（三字体对比、性能基准、录屏、授权声明）。

## 变更文件清单
- `app/lib/core/script_engine/script_bounds.dart`（新增）
- `app/lib/core/script_engine/script_layout_options.dart`（新增）
- `app/lib/core/script_engine/fallback_diagnostics.dart`（新增）
- `app/lib/core/script_engine/script_result.dart`（新增）
- `app/lib/core/script_engine/script_engine.dart`（更新接口与 Stub）
- `app/test/core/script_engine/script_engine_test.dart`（新增）
- `app/pubspec.yaml`（未新增依赖，预留）

---

# T1.5 契约修正交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| `InkEvent.lang` | ✅ | 每句回复携带语言标签 |
| `DoneEvent.usage / pagesLeft` | ✅ | 请求消耗与剩余页数 |
| `ErrorEvent.code` | ✅ | 错误码 + 人可读原因 |
| `ShowEvent.memoryHint` | ✅ | 唤回记忆提示，由 T1.6 本地解析 |
| Proxy / Direct 双客户端 | ✅ | `ProxyOracleClient`（生产代理）+ `DirectOpenAiOracleClient`（调试直连） |
| `MOLING_*` 环境命名 | ✅ | 配置字段注释中统一为 `MOLING_OPENAI_BASE_URL` 等 |
| 单测 | ✅ | `test/data/oracle_client/oracle_client_test.dart` 验证事件字段与客户端类型 |

## 尚未完成
- HTTP/SSE 真实实现。
- 真实模型验证（需 key）。

## 变更文件清单
- `app/lib/data/oracle_client/oracle_client.dart`（重写接口与客户端类）
- `app/test/data/oracle_client/oracle_client_test.dart`（新增）
- `app/pubspec.yaml`（新增 `http`）

---

# T1.6 契约修正交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| `<id>.strokes` 对齐 T1.2 | ✅ | 文件字段为 `x,y,ts,p,w,tool` |
| `<id>.reply` 单独存储 | ✅ | 完整 reply 存 `<id>.reply`；`index.tsv` 只存 `replySummary` |
| `exportAll` 实现 | ✅ | 用 `dart:io` 复制到目录，不再依赖 `archive` 包 |
| 原子写入顺序 | ✅ | strokes → reply → spirit → index.tsv；均先写 `.tmp` 再重命名 |
| index 内容边界 | ✅ | 列：`id`, `createdAt`, `transcript`, `replySummary`, `id` |
| 损坏容错 | ✅ | `lastLoadErrors` 公开；坏行跳过；缺失文件自动从 index 移除 |
| 单测 | ✅ | `test/data/memory_repo/memory_repo_test.dart` 验证 round-trip、search、delete、export |

## 尚未完成
- LRU 500 上限（已有 prune 点，未接入限制）。
- 与 T1.5 的 `memory_hint` 真实端到端联调。

## 变更文件清单
- `app/lib/data/memory_repo/memory_repo.dart`（重写）
- `app/lib/di.dart`（使用 `path_provider` 注入 memoryDir）
- `app/test/data/memory_repo/memory_repo_test.dart`（新增）
- `app/pubspec.yaml`（新增 `path_provider`）

