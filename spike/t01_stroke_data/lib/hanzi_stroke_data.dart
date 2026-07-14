library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:characters/characters.dart';

/// makemeahanzi 坐标系常量：字形设计在 1024 em 方格内，
/// **Y 轴向上**，字面顶 y=900（ascender），字面底 y=-124（descender）。
/// 排版时必须做 `y' = (900 - y) * scale` 翻转，否则字形上下镜像
/// （总架构师第一轮终审返工项 1a）。
const double kEmSize = 1024;
const double kEmAscent = 900;

class Point {
  final double x;
  final double y;
  Point(this.x, this.y);
  Point operator +(Point o) => Point(x + o.x, y + o.y);
  Point operator *(double s) => Point(x * s, y * s);
  Point translate(double dx, double dy) => Point(x + dx, y + dy);
}

class CharGlyph {
  final String character;

  /// 每个 median 是一个笔画的中线点列（makemeahanzi 原始坐标，Y 向上）。
  final List<List<Point>> medians;

  /// SVG 路径（可选，当前 demo 主要用 medians 演示）。
  final List<String> strokePaths;
  final double rawWidth;
  final double rawHeight;
  final double baseline;

  CharGlyph({
    required this.character,
    required this.medians,
    required this.strokePaths,
    required this.rawWidth,
    required this.rawHeight,
    this.baseline = 0,
  });
}

class SpiritStroke {
  final List<Point> points;
  final double width;
  final int durationMs;

  /// 是否为"缺字占位标记"笔画（矩形框 + 斜线），
  /// 而非真实字形笔画。缺字**绝不**静默替换为其他字
  /// （总架构师第一轮终审返工项 2：精灵写错字比不写更糟）。
  final bool isPlaceholder;

  const SpiritStroke(
    this.points, {
    this.width = 4.0,
    this.durationMs = 350,
    this.isPlaceholder = false,
  });
}

/// 排版结果：笔画列表 + 显式缺字诊断。
class LayoutResult {
  /// 全部笔画（含缺字占位标记笔画，见 [SpiritStroke.isPlaceholder]）。
  final List<SpiritStroke> strokes;

  /// 缺字列表，按出现顺序、含重复（供调用方降级决策/上报）。
  final List<String> missingCharacters;

  /// 实际渲染（含占位）的字符数。
  final int renderedCharCount;

  /// 排版占用的总高度（像素），供逐句分页使用。
  final double layoutHeight;

  const LayoutResult({
    required this.strokes,
    required this.missingCharacters,
    required this.renderedCharCount,
    required this.layoutHeight,
  });
}

class PositionedChar {
  final CharGlyph glyph;
  final double x;
  final double y;
  final double size;
  PositionedChar(this.glyph, this.x, this.y, this.size);
}

CharGlyph _loadGlyphFromJson(String character, Map<String, dynamic> json) {
  final mediansRaw = (json['medians'] as List).cast<List<dynamic>>();
  final medians = mediansRaw.map((stroke) {
    return stroke.map((p) {
      final list = (p as List).cast<num>();
      return Point(list[0].toDouble(), list[1].toDouble());
    }).toList();
  }).toList();

  final strokesRaw = (json['strokes'] as List?)?.cast<String>() ?? <String>[];

  double minX = double.infinity, minY = double.infinity;
  double maxX = -double.infinity, maxY = -double.infinity;
  for (final stroke in medians) {
    for (final p in stroke) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
  }

  return CharGlyph(
    character: character,
    medians: medians,
    strokePaths: strokesRaw,
    rawWidth: maxX - minX,
    rawHeight: maxY - minY,
  );
}

CharGlyph loadGlyph(String character, String dataDir) {
  final file = File('$dataDir/$character.json');
  final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  return _loadGlyphFromJson(character, json);
}

/// 加载数据目录下所有可用字形。
Map<String, CharGlyph> loadGlyphSet(String dataDir) {
  final dir = Directory(dataDir);
  final map = <String, CharGlyph>{};
  for (final f in dir.listSync().whereType<File>()) {
    if (!f.path.endsWith('.json')) continue;
    final name = f.uri.pathSegments.last.replaceFirst('.json', '');
    if (name.characters.length != 1) continue;
    final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    map[name] = _loadGlyphFromJson(name, json);
  }
  return map;
}

/// 缺字占位标记：内缩矩形框 + 一条对角斜线（5 笔），
/// 视觉上明确表达"此处缺字"，不冒充任何真实字形。
List<SpiritStroke> _placeholderMarker(
  double cursorX,
  double cursorY,
  double charSize,
) {
  final inset = charSize * 0.15;
  final l = cursorX + inset;
  final t = cursorY + inset;
  final r = cursorX + charSize - inset;
  final b = cursorY + charSize - inset;
  List<Point> seg(double x1, double y1, double x2, double y2) =>
      [Point(x1, y1), Point(x2, y2)];
  const w = 2.0;
  const d = 120;
  return [
    SpiritStroke(seg(l, t, r, t), width: w, durationMs: d, isPlaceholder: true),
    SpiritStroke(seg(r, t, r, b), width: w, durationMs: d, isPlaceholder: true),
    SpiritStroke(seg(r, b, l, b), width: w, durationMs: d, isPlaceholder: true),
    SpiritStroke(seg(l, b, l, t), width: w, durationMs: d, isPlaceholder: true),
    SpiritStroke(seg(l, t, r, b), width: w, durationMs: d, isPlaceholder: true),
  ];
}

/// 判断单个 grapheme 是否为 CJK 汉字。
/// 用 code point 区间而非 UTF-16 码元正则——扩展 B 区汉字是
/// surrogate pair，`split('')` / 码元正则会把它切碎
/// （总架构师第一轮终审返工项 4，改用官方 characters 包迭代）。
bool _isCjk(String grapheme) {
  if (grapheme.runes.length != 1) return false;
  final cp = grapheme.runes.first;
  return (cp >= 0x4E00 && cp <= 0x9FFF) || // 基本区
      (cp >= 0x3400 && cp <= 0x4DBF) || // 扩展 A
      (cp >= 0x20000 && cp <= 0x3134F); // 扩展 B–G
}

/// 将文字排版成 [SpiritStroke] 列表，并返回显式缺字诊断。
///
/// 坐标处理（总架构师第一轮终审三个渲染 bug 的修复方案）：
/// 1. **统一 em 方格缩放**：`scale = charSize / kEmSize`，不按单字 bbox
///    缩放——bbox 缩放会把"一"这类扁字放大到整格，且必须逐字减
///    minX/minY 偏移；em 方格缩放天然保留字形在方格内的设计位置，
///    偏移问题（返工项 1b）随之消除，字与字大小比例正确。
/// 2. **Y 轴翻转**：`y' = (kEmAscent - y) * scale`（返工项 1a）。
/// 3. 逐句分页由调用方用 [LayoutResult.layoutHeight] 完成（返工项 1c，
///    见 bin/demo.dart：每句独立 SVG + 总览按句分行）。
LayoutResult layoutTextWithDiagnostics(
  String text,
  String dataDir, {
  double charSize = 64,
  double lineHeight = 80,
  double maxWidth = 800,
  double letterSpacing = 12,
}) {
  final strokes = <SpiritStroke>[];
  final missing = <String>[];
  var rendered = 0;

  final scale = charSize / kEmSize;
  double cursorX = letterSpacing;
  double cursorY = 0;

  for (final ch in text.characters) {
    if (ch == ' ' || ch == '\n') {
      cursorX += charSize * 0.5;
      continue;
    }
    if (!_isCjk(ch)) {
      // 西文/标点在 M0 demo 中先跳过；后续与 Dancing Script 并排处理。
      cursorX += charSize * 0.5;
      continue;
    }

    // 换行判断：CJK 全角等宽推进。
    if (cursorX + charSize + letterSpacing > maxWidth &&
        cursorX > letterSpacing) {
      cursorX = letterSpacing;
      cursorY += lineHeight;
    }

    final file = File('$dataDir/$ch.json');
    if (!file.existsSync()) {
      // 显式缺字：记录 + 占位标记，绝不替换为其他字。
      missing.add(ch);
      strokes.addAll(_placeholderMarker(cursorX, cursorY, charSize));
      rendered++;
      cursorX += charSize + letterSpacing;
      continue;
    }

    final glyph = loadGlyph(ch, dataDir);
    for (final median in glyph.medians) {
      if (median.isEmpty) continue;
      final points = median.map((p) {
        return Point(
          cursorX + p.x * scale,
          cursorY + (kEmAscent - p.y) * scale,
        );
      }).toList();
      // 模拟软笔：中间粗、两端略细。
      final width = 3.0 + (points.length / 12).clamp(0.0, 4.0);
      strokes.add(SpiritStroke(
        points,
        width: width,
        durationMs: (200 + points.length * 12).clamp(150, 800),
      ));
    }
    rendered++;
    cursorX += charSize + letterSpacing;
  }

  return LayoutResult(
    strokes: strokes,
    missingCharacters: missing,
    renderedCharCount: rendered,
    layoutHeight: cursorY + lineHeight,
  );
}

/// 兼容旧签名：仅返回笔画。缺字诊断请用 [layoutTextWithDiagnostics]。
List<SpiritStroke> layoutText(
  String text,
  String dataDir, {
  double charSize = 64,
  double lineHeight = 80,
  double maxWidth = 800,
  double letterSpacing = 12,
}) =>
    layoutTextWithDiagnostics(
      text,
      dataDir,
      charSize: charSize,
      lineHeight: lineHeight,
      maxWidth: maxWidth,
      letterSpacing: letterSpacing,
    ).strokes;

/// 生成 SVG，便于在浏览器中直接查看笔顺效果。
/// 缺字占位标记以醒目的赭红色绘制，与正常墨色区分。
///
/// [numberStrokes] 为 true 时，在每笔起点标注全局笔画序号（蓝色小字），
/// 供人工笔顺核对：序号顺序 = 精灵落笔顺序。
String renderSvg(
  List<SpiritStroke> strokes, {
  int width = 900,
  int height = 600,
  bool numberStrokes = false,
}) {
  final buffer = StringBuffer();
  buffer.writeln('<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="$height" viewBox="0 0 $width $height">');
  buffer.writeln('  <rect width="100%" height="100%" fill="#faf8f3"/>');
  var index = 0;
  final labels = StringBuffer();
  for (final stroke in strokes) {
    if (stroke.points.isEmpty) continue;
    index++;
    final d = StringBuffer();
    d.write('M ${stroke.points.first.x.toStringAsFixed(1)} ${stroke.points.first.y.toStringAsFixed(1)}');
    for (var i = 1; i < stroke.points.length; i++) {
      final p = stroke.points[i];
      d.write(' L ${p.x.toStringAsFixed(1)} ${p.y.toStringAsFixed(1)}');
    }
    final color = stroke.isPlaceholder ? '#b0532a' : '#2a2520';
    buffer.writeln('  <path d="$d" stroke="$color" stroke-width="${stroke.width.toStringAsFixed(1)}" fill="none" stroke-linecap="round" stroke-linejoin="round"/>');
    if (numberStrokes && !stroke.isPlaceholder) {
      final p0 = stroke.points.first;
      labels.writeln(
          '  <text x="${(p0.x + 2).toStringAsFixed(1)}" y="${(p0.y - 2).toStringAsFixed(1)}" font-size="7" fill="#3a6ea5">$index</text>');
    }
  }
  buffer.write(labels);
  buffer.writeln('</svg>');
  return buffer.toString();
}
