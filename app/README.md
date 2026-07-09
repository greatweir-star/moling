# 墨灵（MoLing）Flutter App

手写日记 / 纸间精灵。M0/M1 阶段内测技术闭环工程。

## 环境

- Flutter 3.x stable
- Dart 3.12+
- iOS 15+ / Android 10+ (API 29)

## 目录结构

```
lib/
├── core/              # 纯 Dart，禁止依赖 Flutter/material
│   ├── models/        # Stroke, SpiritStroke, SessionState 等共享模型
│   ├── state_machine/ # The Loop 状态机
│   ├── ink_engine/    # 用户笔迹捕获/平滑/变宽笔触
│   ├── script_engine/ # 精灵手写合成（双通道）
│   └── animation_director/ # 饮墨/逐笔/涟漪/淡去动画调度
├── data/              # repo + client，禁止 UI 依赖
│   ├── memory_repo/
│   └── oracle_client/
├── presentation/      # UI / widgets / screens / theme
│   └── paper_screen.dart
└── di.dart            # riverpod 依赖注入
test/                  # 与 lib 镜像结构
integration_test/      # 端到端测试
```

## 开发命令

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk
flutter build ios --no-codesign
```

## 核心层隔离检查

```bash
dart tools/check_core_imports.dart
```

CI 中已运行，若 `core/` 出现 `package:flutter/material.dart` import 会失败。

## 阶段目标

- M0：中文手写合成方案验证（T0.1/T0.2）
- M1：完整 Loop 体验（状态机 + 书写 + 合成 + 记忆 + mock）
- M1.5：服务端代理 + 内测闭环

不做：订阅支付、完整账号体系、公开商店材料。
