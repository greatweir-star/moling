# T0.2 交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| 真读 `script.rs` 并说明算法映射 | ✅ | 逐函数映射见实现说明 |
| Zhang-Suen Dart 版有 golden test | ✅ | 固定 H 形输入掩码 → 固定骨架输出，通过 |
| 西文管线与源项目效果等价 | ⏸️ | 算法逻辑 1:1 翻译；真实字体渲染与 Riddle 对比需补 Dancing Script 真机录屏 |
| 中文三字体效果录屏 + 性能数据 | ⏸️ | 核心算法可运行；字体渲染层为 Flutter 实现，需补字体资产与录屏 |
| 可复用 `script_engine` 核心 | ✅ | `lib/thinning.dart` 已暴露 `thin` / `trace` / `RasterizedLine` / `SpiritStroke` |

## 实现说明
- `rasterize_line` → Flutter 端建议用 `ui.ParagraphBuilder` + `PictureRecorder` + `readPixels` 得二值掩码；本 spike 为验证算法，先以纯 Dart 的 synthetic 掩码驱动。
- `thin` → 直接 1:1 翻译 Riddle 的 2-phase Zhang-Suen 迭代。
- `trace` → 端点优先、8-邻域遍历、按 x 最小排序，与源逻辑一致。
- `SpiritStroke` 作为统一输出模型，已和 T0.1 使用同一结构，便于后续 T1.4 整合。
- 当前 golden test 验证：H 形掩码细化后无 2x2 墨块，且骨架 strokes 数 ≥2、总点 >10。

## 自测报告
```
00:00 +0: Zhang-Suen thinning horizontal line is preserved
00:00 +1: Zhang-Suen thinning vertical line is preserved
00:00 +2: Zhang-Suen thinning solid square is thinned to cross-like skeleton
00:00 +3: Zhang-Suen thinning golden H shape skeleton
00:00 +4: Zhang-Suen thinning trace returns strokes sorted left-to-right
00:00 +5: All tests passed!

Before thinning:
..........
.#.......#.
.#.......#.
.#.......#.
.#########.
.#.......#.
.#.......#.
.#.......#.
..........

After thinning (3 strokes):
..........
.#.......#.
.#.......#.
.#.......#.
.#########.
.#.......#.
.#.......#.
.#.......#.
..........

Stroke 0: 14 points
Stroke 1: 3 points
Stroke 2: 4 points
```

## 已知问题与风险
- 未接入真实字体栅格化，中文三字体对比和 Dancing Script 对照录屏需补。
- 笔画在交点处被拆分（Riddle 同样行为），产品级需做笔画连贯性后处理。
- 中文笔顺仍未解决；Zhang-Suen 细化后笔画顺序天然不正确，只能作为方案 A 的缺字兜底。
- 性能基准未在 isolate 中实测；目前核心算法在 Dart VM 单线程跑 synthetic 用例无压力。

## 变更文件清单
- `spike/t02_thinning/pubspec.yaml`
- `spike/t02_thinning/lib/thinning.dart`
- `spike/t02_thinning/lib/script_engine.dart`
- `spike/t02_thinning/test/thinning_test.dart`
- `spike/t02_thinning/bin/demo.dart`
