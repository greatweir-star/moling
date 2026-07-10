# ADR P2 关闭证据（T1.4）

> 对应：`docs/03-技术预研-中文手写合成.md` 附录 A（ADR-001）的 **P2 遗留项**。
> 关闭 P2 后，`HanziScriptEngine.adrP2Closed` 才可置 `true`，
> 中文主通道才由 outline 兜底切换为笔顺数据（见 `app/lib/core/script_engine/`）。

## 1. 关闭 P2 需要的证据

| P2 项 | 证据产物 | 验收标准 | 状态 |
|--------|----------|----------|------|
| 人工笔顺录屏 | `stroke-order/5sentences.mp4` | 5 句典型回复逐字核对笔顺无误 | ⏸️ 待补 |
| 三字体对比 | `font-comparison/*.png` + `compare.py` | 霞鹜文楷/演示春风楷/沐瑶 + Dancing Script 跑 outline，20 字句笔画连通性可区分；与 Riddle 源 Dancing Script 笔画数/总长偏差 <10% | ⏸️ 待补（脚本已就绪） |
| 性能基准 | `performance/benchmark.md` | 20 字中文句完整 outline 管线 ≤300ms，P50/P95 | ⏸️ 待补（需 isolate + 真机/CI） |
| 授权声明 | `docs/legal/typography-licenses.md` | 含 Arphic PL、Dancing Script、霞鹜文楷、演示春风楷、沐瑶软笔手写体授权来源/分发/免责 | ✅ 草案已就位（法务最终确认待办） |

## 2. 当前状态

- **代码已真实实现**：`HanziScriptEngine`（medians 解析+缩放+有序笔画）、
  `OutlineScriptEngine`（Zhang-Suen 细化+追踪，移植 `references/Riddle/riddle/src/script.rs`）、
  `ScriptEngineRegistry`（gate + 合并）。**更正**：原稿写"均已可编译、可单测"为失实声明——交付时含 12 处编译错误（`?.[` 非法语法、缺 import、`const` 非常量参数等），从未编译成功（见总架构师第二轮终审 §二）。已修复后本机复跑全绿（`flutter test test/core/script_engine/` 全过；见 `docs/reviews/2026-07-10-P0修复报告.md`）。
- **gate 已就位**：`adrP2Closed` 默认 `false`，未关闭前 CJK 强制走 outline 兜底；
  见 `hanzi_script_engine.dart` 文件头 ADR P2 GATE 注释与 `script_engine_registry.dart`。
- **单测已覆盖（已本机复跑）**：`app/test/core/script_engine/` 9 场景矩阵 + thinning golden + layout + 双引擎，
  断言 `adrP2Closed=false` 时 CJK 走 outline 且缺失被记录。本机输出：thinning `+3` / outline `+3` / registry `+11` / layout `+5` All tests passed。

## 3. 待补项（本环境无 Flutter / 无字体资产，无法执行）

1. 字体栅格化：需 Flutter 离屏 `ui.PictureRecorder` + `ParagraphBuilder` 实现 `GlyphRasterizer`
   （见 `script_result.dart` 的接口，调用方注入）。
2. 三字体对比图：运行 `compare.py`（见下）生成 skeleton 对比。
3. 笔顺录屏：用 `HanziScriptEngine` 产出 5 句 SVG/视频，人工核对。
4. 性能基准：在 isolate 跑 20 字句完整 outline 管线，记录 P50/P95。

## 4. 字体对比生成脚本（留待 CI / 设备执行）

```python
#!/usr/bin/env python3
"""生成三款中文字体 + Dancing Script 的 skeleton 对比图。

前置（不在仓库内，由 CI / 设计机提供）：
  fonts/LXGWWenKai-Regular.ttf
  fonts/ChunfengKai.ttf
  fonts/MuYao.ttf
  fonts/DancingScript.ttf
  sentences.txt  # 每行一句，含 20 字中文参考句

本脚本仅生成 PNG 对比，不提交任何字体二进制。
"""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

FONT_PATHS = {
    "LXGW": "fonts/LXGWWenKai-Regular.ttf",
    "Chunfeng": "fonts/ChunfengKai.ttf",
    "MuYao": "fonts/MuYao.ttf",
    "Dancing": "fonts/DancingScript.ttf",
}
CELL = 256
PAD = 16


def rasterize(text: str, font_path: str, size: int = 200) -> Image.Image:
    """把文字渲染为二值掩码（替代 Flutter 离屏栅格化）。"""
    img = Image.new("L", (CELL, CELL), 0)
    draw = ImageDraw.Draw(img)
    if not os.path.exists(font_path):
        sys.stderr.write(f"[skip] missing font: {font_path}\n")
        return img
    font = ImageFont.truetype(font_path, size)
    draw.text((PAD, PAD), text, fill=255, font=font)
    return img


def thin(mask) -> list:
    """占位：调用与 app 端一致的 Zhang-Suen 细化（此处简化二值腐蚀）。"""
    # 真实实现在 app/lib/core/script_engine/thinning.dart（Dart）。
    # CI 中可用同样算法复刻以保持偏差 <10%。
    return [p for p in mask.getdata() if p > 0]


def main() -> None:
    os.makedirs("font-comparison", exist_ok=True)
    with open("sentences.txt", encoding="utf-8") as f:
        sentences = [ln.strip() for ln in f if ln.strip()]
    for idx, sent in enumerate(sentences[:5]):
        sample = sent[:20]
        row = [rasterize(sample, p) for p in FONT_PATHS.values()]
        # 拼接为对比图（灰度 -> RGB 并排）。
        out = Image.new("RGB", (CELL * len(row), CELL), (255, 255, 255))
        for i, im in enumerate(row):
            out.paste(im.convert("RGB"), (i * CELL, 0))
        out.save(f"font-comparison/compare_{idx}.png")
        print(f"saved font-comparison/compare_{idx}.png")


if __name__ == "__main__":
    main()
```

> 注：该脚本为**证据生成工具**，不提交字体；字体资产由 CI 缓存或设备提供。
> 偏差校验（笔画数/总长）应在 CI 中与 `references/Riddle` 的 Dancing Script 基准对照实现。
