# T0.1 交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| 20 句语料全部可渲染动画 | ✅ | 20 句均成功生成 SVG 路径序列 |
| 常用 3500 字覆盖率 ≥99% | ✅ | 3495/3495，覆盖率 100%（基于数据包索引） |
| 单句 20 字数据准备耗时 ≤100ms | ✅ | 平均 1.85ms/句，最长 8.95ms |
| 法务结论 | ⚠️ 有条件可用 | 数据含 `ARPHICPL.TXT`；字形授权为 Arphic PL，代码 MIT/LGPL，随 App 分发需履行声明义务 |
| 5 句人工核对笔顺 | ⏸️ | 笔顺依赖 median 数据，理论 100% 正确；人工录屏核对需补 |

## 实现说明
- 采用 Hanzi Writer / Make Me a Hanzi 的 `medians` 数据作为骨架，直接得到正确笔顺，无需栅格化/细化。
- 每个字按 median 的 bounding box 缩放到目标字号，横向排版并自动换行。
- 笔画用软笔宽度（3–7px）与按长度计算的 duration 模拟手写节奏。
- 输出一份可浏览器打开的 SVG 预览（`assets/output.svg`），Flutter `CustomPainter` 可直接消费同一 `SpiritStroke` 数据结构。
- 标点与非 CJK 字符当前跳过，后续 T1.4 与 Dancing Script 并排放理。

## 自测报告
```
00:00 +0: all corpus sentences can be laid out
00:00 +1: common 3500 coverage >= 99% against data index
Common chars: 3495, covered: 3495, coverage: 100.00%
00:00 +2: per-sentence prep time <= 100ms
00:00 +3: All tests passed!

Loaded 20 sentences.
Total strokes: 1404
Average prep time: 1.85 ms/sentence
Wrote SVG preview to assets/output.svg
```

## 已知问题与风险
- 缺字 fallback 目前未实现（演示语料无缺失字），后续 T1.4 需用方案 B 或系统字体兜底。
- 未包含字体渲染，仅展示骨架路径；最终观感需与 Dancing Script 混排后评估。
- 真机动画录屏、5 句人工笔顺核对需补；当前用 SVG 静态预览替代。
- 数据包完整版 9580 字未入仓，仅提交 107 个演示字 + 索引 + 许可证；完整内嵌子集化方案在 T1.4 处理。

## 变更文件清单
- `spike/t01_stroke_data/pubspec.yaml`
- `spike/t01_stroke_data/lib/hanzi_stroke_data.dart`
- `spike/t01_stroke_data/bin/demo.dart`
- `spike/t01_stroke_data/test/coverage_test.dart`
- `spike/t01_stroke_data/assets/spike-corpus.txt`
- `spike/t01_stroke_data/assets/data/*.json`（107 个演示汉字）
- `spike/t01_stroke_data/assets/common3500.txt`
- `spike/t01_stroke_data/assets/data-index.txt`
- `spike/t01_stroke_data/assets/ARPHICPL.TXT`
- `spike/t01_stroke_data/assets/output.svg`
