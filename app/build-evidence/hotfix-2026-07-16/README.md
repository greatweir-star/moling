# 2026-07-16 真机反馈热修证据（0.1.0+4）

## 修复项与根因

| 反馈 | 根因 | 修复 |
|---|---|---|
| 回应写到一半闪退 | 灵墨辉光 MaskFilter.blur 逐帧重绘触发部分真机 Impeller/Vulkan 驱动崩溃 | 辉光改宽笔画低透明度（无 blur shader）+ AndroidManifest 关闭 Impeller 回退 Skia |
| Logo 有黑框 | 方形 legacy 图标被各家启动器蒙版垫黑底 | mipmap-anydpi-v26 自适应图标（夜靛全出血背景层 + 安全区前景层） |
| 回应永远是致歉 ① | **release 包缺 INTERNET 权限**（debug 自动带），网络永远不通 | 主 manifest 显式声明 |
| 回应永远是致歉 ② | 致歉轮归档 reply='' 的页 → 下轮 commit 携带空 assistant content → API 400 →自我中毒循环 | 两客户端过滤空 transcript/reply 历史页 + 回归测试 |
| 逗号画成撇号 | outline 通道 _toLocal 把 y 归一化到 0，低位标点被拉到格顶；且 CJK 标点走了西文字体 | _toLocal 保留 y（掩码纵向位置=格内真实位置）+ 全角标点路由行书字体 |

## 模拟器验证（TestAVD，经 -http-proxy 通网）

- `01-kimi-reply-punctuation-fixed.png`：Kimi 视觉真回应完整写出
  「这几笔墨迹晕开了，我没能读出字句，是你想画下什么吗？」——
  两个逗号低位正确、问号正常、全程无崩溃（Skia + 无 blur 辉光）。
- `02-adaptive-icon.png`：自适应图标满铺圆形蒙版，无黑框。
- debug 轨迹（logcat [moling]）：INK/TRANSCRIPT/Done 事件时序正确；
  Kimi 对三条抽象线的转写为 `|-|`（如实）。

## 质量红线

analyze 0/0/0；整仓 `flutter test --concurrency=1` +226 全绿（新增空
assistant 过滤回归 1 条）；core 无 Flutter import。

## 附注

- 模拟器直连 api.kimi.com TCP 不通为本机代理环境所致（宿主机需
  Clash 代理），以 `-http-proxy http://127.0.0.1:7897` 启动模拟器解决；
  真机蜂窝/家用 Wi-Fi 直连不受影响。
- 新增 `app/tool/kimi_probe.dart`：宿主机直跑真实客户端全链路的排障探针。
