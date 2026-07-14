# T0.1 交付说明

> 2026-07-14 返工版（v0.2.0）。返工依据：总架构师第一轮终审 T0.1 返工项 1–4
> （docs/reviews/2026-07-09-总架构师第一轮终审.md）。

## 返工项修复情况

| 返工项 | 状态 | 修复方式 |
|---|---|---|
| 1a. medians Y 轴向上未翻转 → 字形上下镜像 | ✅ 已修 | `y' = (kEmAscent - y) * scale`（kEmAscent=900，makemeahanzi em 方格常量）；回归测试：`三`首笔（上横）屏幕 Y 必须小于末笔 |
| 1b. 缩放未减 minX/minY 偏移 → 间距混乱/飞线 | ✅ 已修（方案升级） | 放弃单字 bbox 缩放，改**统一 em 方格缩放**（`scale = charSize / 1024`）：偏移问题天然消除，且扁字（如"一"）不再被 bbox 放大到整格，字与字比例正确。回归测试：`一`保持扁平且落在自己的 em 格内；相邻字不叠画 |
| 1c. 20 句叠画进同一 SVG | ✅ 已修 | `bin/demo.dart` 重写：每句独立 `assets/preview/sentence-XX.svg`（字号 112，带蓝色笔画序号供人工笔顺核对）+ 总览 `assets/output.svg` 按 `layoutHeight` 垂直堆叠不重叠 |
| 2. 缺字静默替换为"一"（红线级） | ✅ 已修 | 缺字绘制赭红色"框+斜线"占位标记（`SpiritStroke.isPlaceholder`），并通过 `LayoutResult.missingCharacters` 按出现顺序（含重复）暴露给调用方。视觉证据：`assets/preview/missing-char-demo.svg` |
| 3. 5 句人工核对笔顺 | ⏸️ 待总架构师亲验 | 可读逐句 SVG 已就绪（每笔起点标注落笔序号，序号顺序=笔顺）。开发侧抽查 sentence-01"我听见你了"：我 1–7 / 听 8–14 / 见 15–18 / 你 19–25 / 了 26–27，笔画数均与规范一致 |
| 4. `split('')` 按 UTF-16 码元切分 | ✅ 已修 | 改用官方 `characters` 包迭代 grapheme；CJK 判定改 code point 区间（基本区/扩展 A/扩展 B–G）。回归测试：扩展 B 区 `𠮷`（surrogate pair）不碎裂、整字上报缺字 |

## 原验收项（返工后复跑）

| 验收项 | 状态 | 说明 |
|---|---|---|
| 20 句语料全部可渲染 | ✅ | 20 句、1404 笔画，逐句 SVG 可读 |
| 常用 3500 字覆盖率 ≥99% | ✅ | 3495/3495，100%（基于数据包索引） |
| 单句 20 字数据准备耗时 ≤100ms | ✅ | 平均 1.58ms/句 |
| 法务结论 | ⚠️ 有条件可用 | 数据含 `ARPHICPL.TXT`；字形授权 Arphic PL，随 App 分发需履行声明义务 |
| 缺字显式化 | ✅ | 见上表返工项 2 |

## 自测报告（2026-07-14 本机复跑，verbatim）

```
dart test
00:00 +10: All tests passed!

dart run bin/demo.dart
Loaded 20 sentences.
...
Total strokes: 1404
Average prep time: 1.58 ms/sentence
Missing characters: none
Wrote stacked preview to assets/output.svg
Wrote per-sentence previews to assets/preview/sentence-01..20.svg
```

测试 10 条：原 3 条（语料排版/覆盖率/耗时）+ 新增 7 条（Y 翻转、em 方格缩放、
相邻字不叠画、缺字显式标记、缺字顺序含重复、扩展 B 区 grapheme、layoutHeight 换行增长）。

## 人工核对入口（给总架构师）

- 逐句预览：`assets/preview/sentence-01.svg` … `sentence-20.svg`（浏览器直接打开；
  蓝色小字为落笔序号，核对笔顺用）
- 缺字标记演示：`assets/preview/missing-char-demo.svg`（"这/字"正常墨色，
  "个/龘/缺/失"为赭红占位框——107 字演示包外的字均显式标缺）
- 总览：`assets/output.svg`（20 句垂直堆叠）

## 已知问题与风险

- 演示数据包仅 107 字（demo 语料全覆盖）；完整 9580 字数据包未入仓，
  完整内嵌与子集化方案在 T1.4 处理。
- 西文/标点仍跳过，后续与 Dancing Script 并排处理（T1.4）。
- 静态 SVG 序号可核对笔顺，但"逐笔动画观感"仍需真机/Flutter 动画证据
  （随 T1.4 中文主通道验收）。

## 变更文件清单（本次返工）

- `spike/t01_stroke_data/lib/hanzi_stroke_data.dart`（坐标系修复 + LayoutResult + 缺字显式化 + characters 包）
- `spike/t01_stroke_data/bin/demo.dart`（逐句分页预览重写）
- `spike/t01_stroke_data/bin/missing_char_demo.dart`（新增，缺字标记视觉证据）
- `spike/t01_stroke_data/test/coverage_test.dart`（3 → 10 条）
- `spike/t01_stroke_data/pubspec.yaml`（+characters，版本 0.2.0）
- `spike/t01_stroke_data/assets/preview/`（新增逐句 SVG）
- `spike/t01_stroke_data/assets/output.svg`（重新生成，不再叠画）
