/// 中文笔顺主通道：加载 Hanzi Writer / Make Me a Hanzi 的 medians 数据，
/// 直接得到「有序、笔顺正确」的 [SpiritStroke]，跳过栅格化/细化。
///
/// ⚠════════════ ADR P2 GATE ════════════
/// 依据 docs/03-技术预研-中文手写合成.md 附录 A（ADR-001）的 P2 遗留项：
/// 本引擎是中文主通道，**但在 ADR P2 关闭前不得作为 CJK 默认/激活路径**。
/// 它通过构造标志 `adrP2Closed` 被 gate 住：仅当 `adrP2Closed` == true 时，
/// [ScriptEngineRegistry] 才把它选为中文主通道；否则中文走
/// [OutlineScriptEngine]（outline 兜底）。关闭证据见
/// `spike/adr-evidence/README.md`。
/// 代码本身（解析 + 排序）真实实现，可独立验证。
library;

import 'dart:convert';

import 'package:moling_app/core/script_engine/script_engine.dart';

/// 中文笔顺字形数据源（medians）。
///
/// 真实实现从资产加载（[AssetHanziGlyphSource]），测试用
/// [MemoryHanziGlyphSource] 注入。
abstract class HanziGlyphSource {
  /// 返回 [char] 的 medians：`strokes × points × [x, y]`，
  /// 坐标系为 Make Me a Hanzi 的 1024×1024 网格（原点左上，y 向下）。
  /// 缺失返回 null。
  Future<List<List<List<double>>>?> mediansFor(String char);
}

/// 内存数据源（测试用）。
class MemoryHanziGlyphSource implements HanziGlyphSource {
  /// 创建内存数据源。
  const MemoryHanziGlyphSource(this.data);

  /// 字符 → medians 映射。
  final Map<String, List<List<List<double>>>> data;

  @override
  Future<List<List<List<double>>>?> mediansFor(String char) async => data[char];
}

/// 资产数据源：注入 `char → JSON 文本` 的加载函数（asset 路径由调用方提供）。
class AssetHanziGlyphSource implements HanziGlyphSource {
  /// 创建资产数据源。
  AssetHanziGlyphSource(this.loadJson);

  /// 加载某字符的 medians JSON 文本。
  final Future<String> Function(String char) loadJson;

  final Map<String, List<List<List<double>>>> _cache = {};
  final Set<String> _missing = {};

  @override
  Future<List<List<List<double>>>?> mediansFor(String char) async {
    if (_missing.contains(char)) return null;
    final cached = _cache[char];
    if (cached != null) return cached;
    try {
      final jsonStr = await loadJson(char);
      final decoded = jsonDecode(jsonStr);
      final mediansSource = decoded is Map ? decoded['medians'] : null;
      final medians = _parseMedians(mediansSource);
      if (medians == null) {
        _missing.add(char);
        return null;
      }
      _cache[char] = medians;
      return medians;
    } on Exception {
      _missing.add(char);
      return null;
    }
  }
}

List<List<List<double>>>? _parseMedians(Object? raw) {
  if (raw is! List || raw.isEmpty) return null;
  final out = <List<List<double>>>[];
  for (final stroke in raw) {
    if (stroke is! List) return null;
    final strokeList = stroke as List<Object?>;
    final pts = <List<double>>[];
    for (final p in strokeList) {
      if (p is! List || p.length < 2) return null;
      final point = p as List<Object?>;
      final x = (point[0] as num?)?.toDouble() ?? 0.0;
      final y = (point[1] as num?)?.toDouble() ?? 0.0;
      pts.add([x, y]);
    }
    out.add(pts);
  }
  return out;
}

/// 中文笔顺主通道引擎（受 ADR P2 gate 约束，见文件头）。
class HanziScriptEngine implements ScriptEngine {
  /// 创建笔顺引擎。
  ///
  /// [adrP2Closed] 默认 false：**未关闭前不作为中文主通道**。
  /// [source] 提供 medians 数据。
  HanziScriptEngine({required this.source, this.adrP2Closed = false});

  /// 笔顺数据源。
  final HanziGlyphSource source;

  /// ADR P2 关闭标志。仅当为 true 时本引擎才作为中文主通道被 Registry 选用。
  final bool adrP2Closed;

  /// 渲染单个中文字形：把 medians 缩放到 `options.fontSize` 并转为有序笔画。
  Future<GlyphRender> renderGlyph(
    String char,
    ScriptLayoutOptions options, {
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    final medians = await source.mediansFor(char);
    if (medians == null || medians.isEmpty) {
      return const GlyphRender(strokes: [], inked: false);
    }
    final scale = options.fontSize / 1024.0;
    final strokes = <SpiritStroke>[];
    for (final m in medians) {
      if (m.isEmpty) continue;
      final pts = m
          .map((p) => SpiritPoint(p[0] * scale, p[1] * scale))
          .toList();
      strokes.add(
        SpiritStroke(
          points: pts,
          // 细笔锋：过粗会让笔顺字失去行书的清瘦感（真机反馈调优）。
          width: options.fontSize * 0.05,
          durationMs: _strokeDuration(pts.length, options),
        ),
      );
    }
    if (strokes.isNotEmpty) {
      return GlyphRender(strokes: strokes, inked: true);
    }
    if (fallback == FallbackPolicy.placeholder) {
      return GlyphRender(
        strokes: [
          SpiritStroke(
            points: [
              const SpiritPoint(0, 0),
              SpiritPoint(options.fontSize, 0),
              SpiritPoint(options.fontSize, options.fontSize),
              SpiritPoint(0, options.fontSize),
            ],
            width: options.fontSize * 0.06,
            durationMs: 200,
          ),
        ],
        inked: true,
        placeholder: true,
      );
    }
    return const GlyphRender(strokes: [], inked: false);
  }

  @override
  Future<ScriptResult> synthesize(
    String sentence,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    // 注意：笔顺通道不需要栅格化（[rasterizer] 在此被忽略）。
    final render = await renderGlyph(sentence, options, fallback: fallback);
    final bounds = _boundsOf(render.strokes);
    // 占位框不是真实笔顺命中：诊断上按缺失处理。
    final realInk = render.inked && !render.placeholder;
    final diag = FallbackDiagnostics(
      totalCharacters: render.inked ? 1 : 0,
      hanziDataHits: realInk ? 1 : 0,
      outlineFallbacks: 0,
      missingCharacters: realInk ? const [] : [sentence],
      summary: realInk ? 'hanzi 1' : 'hanzi 0 (missing)',
    );
    return ScriptResult(
      strokes: render.strokes,
      bounds: bounds,
      lineBreaks: const [0],
      durationHintMs: _durationHint(render.strokes),
      diagnostics: diag,
      degradationLevel:
          realInk ? DegradationLevel.normal : DegradationLevel.degraded,
    );
  }
}

/// 单笔时长：随笔画点数轻微增长，但保持轻快——过慢的逐笔动画在
/// 真机上被反馈为「回复太慢」（一句 10 字应在数秒内写完）。
int _strokeDuration(int pointCount, ScriptLayoutOptions options) =>
    (36 + pointCount.clamp(1, 24) * 7).clamp(60, 220);

ScriptBounds _boundsOf(List<SpiritStroke> strokes) {
  if (strokes.isEmpty) return ScriptBounds.empty;
  var left = double.infinity;
  var top = double.infinity;
  var right = double.negativeInfinity;
  var bottom = double.negativeInfinity;
  for (final s in strokes) {
    for (final pt in s.points) {
      left = left < pt.x ? left : pt.x;
      top = top < pt.y ? top : pt.y;
      right = right > pt.x ? right : pt.x;
      bottom = bottom > pt.y ? bottom : pt.y;
    }
  }
  return ScriptBounds(left: left, top: top, right: right, bottom: bottom);
}

int _durationHint(List<SpiritStroke> strokes) =>
    strokes.fold(0, (sum, s) => sum + s.durationMs);
