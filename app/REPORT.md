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
