# 行书回复 + 魔法感视觉统一 模拟器验证（2026-07-14）

环境：TestAVD（Android 14 模拟器，swiftshader）+ `MOLING_SCENARIO=interrupt` debug 包。

| 截图 | 内容 |
|---|---|
| 01-guide.png | 引导页新风格：夜靛底、烛金"墨灵"标题带灵墨辉光、金边紫钮、右上角星光菜单（auto_awesome） |
| 05-reply-tuned-more.png | 完整闭环：羊皮纸+烛光晕影、用户松烟墨笔迹、左上角灵墨行书回应（龙藏体 32px + 辉光收敛版） |
| 06-reply-crop.png | 回应特写："句子A。"行书连笔骨架 + 紫色灵墨辉光，笔画清晰 |

调参记录：
- 回复字号 26 → 32（行书连笔小字号下骨架追踪偏糊）
- 辉光 widthScale 1.9 → 1.5、alpha 0.30 → 0.20、blur 2.4 → 2.0
  （首版辉光盖过字形，见会话记录 02/03 截图）

设计令牌：`app/lib/presentation/moling_theme.dart`（烛光书房 · 纸间有灵）。
字体授权：LongCang OFL-1.1，证据 `docs/legal/OFL-LongCang.txt`。
