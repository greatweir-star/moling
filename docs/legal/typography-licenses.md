# 字体与笔顺数据授权声明（T1.4 / ADR-001）

> 版本 v1.0 ｜ 2026-07-09 ｜ 维护：T1.4 开发智能体
> 用途：随墨灵 App 分发所需字体与笔顺数据的授权来源、分发义务与免责模板。
> 重要：本文件是**授权归档草案**，正式分发前须经法务最终确认。
> 红线：本仓库**不提交任何字体二进制或 95MB 全量数据集**（见 `plans/T1.4-brief-plan.md` §5）。

## 1. 资产清单与授权来源

| 资产 | 用途 | 授权 | 来源 | 是否入库 |
|------|------|------|------|----------|
| hanzi-writer-data（medians） | 中文笔顺主通道 | **Arphic PL** | https://github.com/chanind/hanzi-writer-data（衍生自 Make Me a Hanzi） | 仅子集化 JSON（<8MB），不提交全量 |
| Dancing Script | 西文手写体通道 | **OFL-1.1** | https://fonts.google.com/specimen/Dancing+Script | 仅 .ttf，路径注入 `assets/fonts/` |
| 霞鹜文楷 LXGW WenKai | 中文 outline 兜底（备用） | **OFL-1.1** | https://github.com/lxgw/LxgwWenKai | 仅 .ttf，路径注入 `assets/fonts/` |
| 马善政行楷 Ma Shan Zheng | 中文行楷（回复备选） | **OFL-1.1** | https://fonts.google.com/specimen/Ma+Shan+Zheng | 仅 .ttf，路径注入 `assets/fonts/` |
| 龙藏体 Long Cang | **中文行书主字体**（精灵回复，2026-07-14 起） | **OFL-1.1** | https://fonts.google.com/specimen/Long+Cang ；许可证 `docs/legal/OFL-LongCang.txt` | 仅 .ttf，路径注入 `assets/fonts/` |
| 演示春风楷 | 中文缺字 outline 兜底 | **免费商用**（需归档官方授权页） | 站酷/官方下载页（待补 URL） | 仅 .ttf，路径注入 `assets/fonts/` |
| 沐瑶软笔手写体 | 中文缺字 outline 兜底 | **免费商用**（需归档官方授权页） | 字体天下/官方下载页（待补 URL） | 仅 .ttf，路径注入 `assets/fonts/` |

## 2. 各授权分发义务

### 2.1 Arphic PL（笔顺数据）
- 衍生字形须**保持同协议（Arphic PL）开放**，随 App 分发时须附带许可证文本。
- 代码部分（hanzi-writer 解析逻辑）为 MIT/LGPL，与数据授权分离。
- **履行动作**：在 App 内「关于/开源许可」页列出 Arphic PL 全文链接；分发包内含 `ARPHICPL.TXT`（参考 `spike/t01_stroke_data/assets/ARPHICPL.TXT`）。

### 2.2 OFL-1.1（Dancing Script、霞鹜文楷）
- 可免费用于商业分发；若**修改字形**须更名；须随包提供 LICENSE。
- **履行动作**：`assets/fonts/` 同目录放置 `OFL.txt`；「开源许可」页列出。

### 2.3 免费商用中文字体（演示春风楷、沐瑶软笔手写体）
- 个人/商业免费，但**须保留授权方署名与声明**，不得二次转售字体本身。
- **履行动作**：归档官方授权页截图/URL 至 `docs/legal/font-archives/`；「开源许可」页列出字体名称与版权方。

## 3. 分发声明模板（写入 App「开源许可」页）

```
墨灵（MoLing）使用的字体与笔顺数据及其授权如下：
- 中文笔顺数据：基于 hanzi-writer-data，字形授权 Arphic PL。
- Long Cang（龙藏体行书）：SIL OFL-1.1。
- Ma Shan Zheng（马善政行楷）：SIL OFL-1.1。
- Dancing Script：SCRIPT（作者 Robert Leuschke），OFL-1.1。
- 霞鹜文楷（LXGW WenKai）：OFL-1.1。
- 演示春风楷 / 沐瑶软笔手写体：免费商用，版权归原作者所有。
完整许可证文本见应用内「开源许可」或项目仓库 docs/legal/。
```

## 4. 免责模板（README / 内测说明）

```
本产品使用的第三方字体与笔顺数据按各自许可证分发。
笔顺数据依据 Arphic PL 公开；中文字体依各自免费商用授权使用。
若权利方对使用方式有异议，请联系 <邮箱> 处理。
```

## 5. 待办（关闭 ADR P2 前置）
- [ ] 法务确认 Arphic PL 内嵌分发姿势（含子集化后是否仍需全文附带）。
- [ ] 补全演示春风楷、沐瑶软笔手写体的官方授权 URL 与归档。
- [ ] 真机渲染三款中文字体 + Dancing Script 的 skeleton 对比图（见 `spike/adr-evidence/`）。
- [ ] 性能基准落 `spike/adr-evidence/performance/benchmark.md`。
