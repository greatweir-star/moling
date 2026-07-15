# 2026-07-15 真机反馈修复 + 中文笔顺主通道启用 — 模拟器验证证据

> 环境：TestAVD (Android 14, API 34) / release APK（SHA-256 前缀 4586d6dd41f0ef32）
> 全部截图为 `adb exec-out screencap` 实拍。

## 修复的真机反馈（用户实测三问题）

1. **手写字迹一直不消失** → 饮墨动画现在真实"喝墨"：InkLayer 随 `_inkOpacity`
   1s 渐隐，饮墨完成由控制器统一 `inkHandle.clear()`；归档改用饮墨时快照。
2. **回应内容是英文异常原文**（`Failed host lookup...`）→ `EmitExcuse` 白名单 +
   亲和中文映射（「墨迹被风吹散了，请稍后再写给我。」）；DeepSeek 客户端不再
   携带异常原文。
3. **默认场景闭环没体现** → 根因是 DeepSeek API 纯文本（image_url 实测 400）+
   deepseek-v4-pro 为推理模型（content 常被 reasoning 吃掉为空）。已切
   deepseek-chat + 纯文本"感应墨迹"人格；模拟器实测真实回应可写出。

## 顺带根除的三个竞态（真机同样会踩）

| 竞态 | 症状 | 修复 |
|---|---|---|
| 空页 idle 饮墨 | turn 结束后 2.8s 自动"饮"空页 → StreamError 被 drinking 丢弃 → 永久卡 thinking（写字无响应） | `_startIdleTimer` 空页发 `pageEmpty: true`，listening 原地保持 |
| staged 合并死锁 | A 句画完快于 B 句合成时，写笔定时器自停，staged 永不合并 → 回复只写一句卡死 | staged 到达时定时器已停则立即合并+重启 |
| 栅格化事件丢失 | 栅格化落后于饮墨结束时 `PageRasterReady` 被冻结状态机丢弃 → AskOracle 永不执行 | 控制器检测 thinking 态直接执行询墨 |

另：写字/淡出动画由"每 tick 固定 +16ms"改为**单调墙钟增量**——高负载下不再慢动作
（真机"回复太慢"成因之一；也让测试套件从 4 分钟降到 2:20 且不再 flake）。

## 中文笔顺主通道（ADR-001 方案 A）启用

- 内置 `assets/hanzi/medians-3500.json`（hanzi-writer-data 子集化，3495 字全命中，
  2.0MB，坐标已预翻转；Arphic PL 许可证随包分发）。
- `BundledHanziGlyphSource` + `buildM1ScriptEngine(hanziSource:)` 开启
  `adrP2Closed` gate；缺字逐字回退 outline。
- 笔画细化（0.05×fontSize）+ 提速（单笔 60–220ms × fast 0.7）；
  辉光减淡（alpha 0.14）。

## 截图

| 文件 | 内容 |
|---|---|
| 01-hanzi-reply-writing.png | 笔顺主通道逐笔写出「墨迹初…」，行意清瘦、靛紫微光；用户笔迹已被饮掉 |
| 02-second-round-drinking.png | 第二轮饮墨正常（此前必卡死的场景）：纸面干净 + 沉思光点 |
| 03-excuse-graceful.png | 网络失败时优雅降级：「墨迹被风吹散」以笔顺行书写出 |
| 04-final-loop-reply.png | 最终发布包实测：真实 DeepSeek 回应开始逐笔写出 |

## 质量红线（2026-07-15 本机复跑）

```
flutter analyze → No issues found!
flutter test --concurrency=1 → +212: All tests passed!（连续 3 次控制器专项全绿，用时稳定 2:20）
dart tools/check_core_imports.dart → No Flutter imports found in core/.
```

## 追加：Kimi 视觉直连（同日）

- `05-kimi-vision-reply.png`：Kimi (for Coding) 视觉模型驱动的回应逐笔写出；
  host 侧实测对真实手写页 PNG 转写一字不差（「我听见你了」→ ⁂我听见你了）。
- 发布包 SHA-256 前缀 d8cd60605b3732a0。
