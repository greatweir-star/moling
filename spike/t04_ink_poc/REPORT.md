# T0.4 交付说明

## 完成情况
| 验收项 | 状态 | 说明 |
|---|---|---|
| 最小 Flutter app 可运行 | ✅ | `spike/t04_ink_poc/` 工程，`flutter analyze` 零告警，`flutter test` 通过 |
| 书写延迟 P95 ≤40ms | ⏸️ | 延迟埋点代码已就绪；真机数据需补（当前环境无 Android/iOS 设备） |
| 快速书写无断触/折线 | ✅ | 已加简单移动平均平滑；真机快速书写需补录屏 |
| 饮墨效果“溶入纸中” | 部分完成 | 当前为 per-stroke alpha 渐变；per-pixel noise dissolve 已留接口 |
| stylus 压感代码路径 | ✅ | 根据 `PointerDeviceKind` 区分，iPad 到手后补测 |

## 实现说明
- 全屏 `Listener` + `CustomPaint` + `InkPainter`，无 AppBar/工具栏，仅在测试阶段保留两个 FAB。
- 平滑：3 点移动平均；笔宽：手指基础 4px，速度越快越细；触控笔随压力。
- 饮墨：按 `AnimationController` 2s 内改变全局 alpha，实现“整页淡出”基础版。
- 延迟：用 `DateTime.now().microsecondsSinceEpoch - event.timeStamp.inMicroseconds` 计算，写入 `_latencies` 列表，后续可导出直方图。

## 自测报告
```
Analyzing t04_ink_poc...
No issues found! (ran in 6.2s)

00:00 +0: Ink app renders paper page
00:00 +1: Drink button disabled when empty
00:00 +2: All tests passed!
```

## 已知问题与风险
- 真机延迟数据缺失；当前环境无 Android 设备，iPhone 晚到后补测。
- 饮墨动画目前为整页 alpha 渐变，离“墨水渗入纸纹”的视觉效果还差一步，需接入 per-pixel noise / 纸纹 mask。
- 两指擦除、三指撤销、自动滚动等手势未在本 PoC 实现，归 T1.8。
- 书写速度→笔宽映射参数未在真机上调优。

## 变更文件清单
- `spike/t04_ink_poc/pubspec.yaml`
- `spike/t04_ink_poc/lib/main.dart`
- `spike/t04_ink_poc/lib/paper_page.dart`
- `spike/t04_ink_poc/lib/ink_painter.dart`
- `spike/t04_ink_poc/lib/stroke.dart`
- `spike/t04_ink_poc/test/widget_test.dart`
