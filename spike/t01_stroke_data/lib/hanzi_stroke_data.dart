library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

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
  /// 每个 median 是一个笔画的中线点列。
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
  const SpiritStroke(this.points, {this.width = 4.0, this.durationMs = 350});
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
    if (name.length != 1) continue;
    final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    map[name] = _loadGlyphFromJson(name, json);
  }
  return map;
}

/// 将文字排版成 [SpiritStroke] 列表。
/// 当前仅支持 CJK 字符；标点与空格直接跳过并留空。
List<SpiritStroke> layoutText(
  String text,
  String dataDir, {
  double charSize = 64,
  double lineHeight = 80,
  double maxWidth = 800,
  double letterSpacing = 12,
}) {
  final strokes = <SpiritStroke>[];
  final fallback = loadGlyph('一', dataDir); // 占位，实际不存在会抛异常

  double cursorX = letterSpacing;
  double cursorY = lineHeight;
  CharGlyph? prev;

  for (final ch in text.characters) {
    // 简单跳过非 CJK 和标点；空格作为空位。
    if (ch == ' ' || ch == '\n') {
      cursorX += charSize * 0.5;
      continue;
    }
    if (RegExp(r'[^\u4e00-\u9fff]').hasMatch(ch)) {
      // 西文/标点在 M0 demo 中先跳过；后续与 Dancing Script 并排处理。
      cursorX += charSize * 0.5;
      continue;
    }

    final glyph = File('$dataDir/$ch.json').existsSync() ? loadGlyph(ch, dataDir) : fallback;
    final scale = glyph.rawHeight > 0 ? charSize / glyph.rawHeight : 1.0;
    final scaledWidth = glyph.rawWidth * scale;

    if (cursorX + scaledWidth + letterSpacing > maxWidth && cursorX > letterSpacing) {
      cursorX = letterSpacing;
      cursorY += lineHeight;
    }

    for (final median in glyph.medians) {
      if (median.isEmpty) continue;
      final points = median.map((p) {
        final sp = p * scale;
        return sp.translate(cursorX, cursorY - charSize);
      }).toList();
      // 模拟软笔：中间粗、两端略细。
      final width = 3.0 + (points.length / 12).clamp(0.0, 4.0);
      strokes.add(SpiritStroke(points, width: width, durationMs: (200 + points.length * 12).clamp(150, 800)));
    }

    cursorX += scaledWidth + letterSpacing;
    prev = glyph;
  }
  return strokes;
}

/// 生成 SVG，便于在浏览器中直接查看笔顺效果。
String renderSvg(List<SpiritStroke> strokes, {int width = 900, int height = 600}) {
  final buffer = StringBuffer();
  buffer.writeln('<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="$height" viewBox="0 0 $width $height">');
  buffer.writeln('  <rect width="100%" height="100%" fill="#faf8f3"/>');
  for (final stroke in strokes) {
    if (stroke.points.isEmpty) continue;
    final d = StringBuffer();
    d.write('M ${stroke.points.first.x.toStringAsFixed(1)} ${stroke.points.first.y.toStringAsFixed(1)}');
    for (var i = 1; i < stroke.points.length; i++) {
      final p = stroke.points[i];
      d.write(' L ${p.x.toStringAsFixed(1)} ${p.y.toStringAsFixed(1)}');
    }
    buffer.writeln('  <path d="$d" stroke="#2a2520" stroke-width="${stroke.width.toStringAsFixed(1)}" fill="none" stroke-linecap="round" stroke-linejoin="round"/>');
  }
  buffer.writeln('</svg>');
  return buffer.toString();
}

extension on String {
  Iterable<String> get characters => split('');
}
