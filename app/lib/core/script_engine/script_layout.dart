/// 纯 Dart 排版引擎：按 Unicode 脚本分段、在 maxWidth 处换行、基线对齐。
///
/// 不依赖字体栅格化——字形宽度由可注入的 [GlyphMetrics] 提供，
/// 默认启发式见 [defaultGlyphWidth]。字符/行位置以 [LaidOutGlyph] 产出，
/// [ScriptLayout.lineBreaks] 给出每行首个字形在列表中的索引。
library;

import 'package:moling_app/core/script_engine/script_bounds.dart';
import 'package:moling_app/core/script_engine/script_layout_options.dart';

/// 字符脚本类型。
enum ScriptType {
  /// 中日韩表意文字（CJK Unified / Ext-A / 兼容）。
  cjk,

  /// 拉丁字母。
  latin,

  /// 数字 0-9。
  digit,

  /// 标点（ASCII 与全角 CJK 标点）。
  punctuation,

  /// emoji（非渲染目标，按策略跳过/占位）。
  emoji,

  /// 空格（排版断行点，不产字形）。
  space,

  /// 未分类字符。
  unknown,
}

/// 排版后的单个字形位置（逻辑坐标）。
class LaidOutGlyph {
  /// 创建排版字形。
  const LaidOutGlyph({
    required this.char,
    required this.script,
    required this.x,
    required this.line,
    required this.topY,
  });

  /// 原始字符。
  final String char;

  /// 脚本类型。
  final ScriptType script;

  /// 字形单元格左边界（逻辑 x）。
  final double x;

  /// 行号（自 0 起）。
  final int line;

  /// 字形单元格上边界（逻辑 y）。
  final double topY;
}

/// 整句排版结果。
class ScriptLayout {
  /// 创建排版结果。
  const ScriptLayout({
    required this.glyphs,
    required this.lineBreaks,
    required this.bounds,
  });

  /// 所有字形（按书写顺序）。
  final List<LaidOutGlyph> glyphs;

  /// 每行首个字形在 [glyphs] 中的索引。
  final List<int> lineBreaks;

  /// 整页逻辑边界。
  final ScriptBounds bounds;
}

/// 字形宽度度量（字符 + 脚本 + 布局选项 → 逻辑宽度）。
typedef GlyphMetrics = double Function(
  String char,
  ScriptType script,
  ScriptLayoutOptions options,
);

/// 判定单个字符的脚本类型。
ScriptType classify(String char) {
  if (char == ' ') return ScriptType.space;
  final code = char.runes.first;
  // emoji：常见 astral 与符号区。
  if (code >= 0x1F000 ||
      (code >= 0x1F300 && code <= 0x1FAFF) ||
      (code >= 0x2600 && code <= 0x27BF) ||
      (code >= 0x2B00 && code <= 0x2BFF) ||
      (code >= 0xFE00 && code <= 0xFE0F)) {
    return ScriptType.emoji;
  }
  // CJK：Unified (含「龘」U+9F98) / Ext-A / 兼容。
  if ((code >= 0x4E00 && code <= 0x9FFF) ||
      (code >= 0x3400 && code <= 0x4DBF) ||
      (code >= 0xF900 && code <= 0xFAFF) ||
      (code >= 0x20000 && code <= 0x2A6DF)) {
    return ScriptType.cjk;
  }
  if (code >= 0x30 && code <= 0x39) return ScriptType.digit;
  // 拉丁字母（含基本拉丁与部分拉丁扩展）。
  if ((code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A) ||
      (code >= 0xC0 && code <= 0x24F)) {
    return ScriptType.latin;
  }
  // 标点：ASCII 标点 + 全角/CJK 标点区。
  final isAsciiPunct = (code >= 0x21 && code <= 0x2F) ||
      (code >= 0x3A && code <= 0x40) ||
      (code >= 0x5B && code <= 0x60) ||
      (code >= 0x7B && code <= 0x7E);
  final isCjkPunct =
      (code >= 0x3000 && code <= 0x303F) || (code >= 0xFF00 && code <= 0xFFEF);
  if (isAsciiPunct || isCjkPunct) return ScriptType.punctuation;
  return ScriptType.unknown;
}

/// 默认字形宽度启发式（逻辑像素）。
///
/// CJK 视作满格正方形（= fontSize）；拉丁/数字按 0.56em；
/// 标点 0.3em；空格 0.3em；emoji 满格。真实宽度差异由 Flutter 端
/// 的度量实现覆盖（注入 [ScriptLayoutEngine.metrics]）。
double defaultGlyphWidth(
  String char,
  ScriptType script,
  ScriptLayoutOptions options,
) {
  switch (script) {
    case ScriptType.cjk:
    case ScriptType.emoji:
      return options.fontSize;
    case ScriptType.latin:
    case ScriptType.digit:
      return options.fontSize * 0.56;
    case ScriptType.punctuation:
    case ScriptType.space:
      return options.fontSize * 0.3;
    case ScriptType.unknown:
      return options.fontSize * 0.5;
  }
}

/// 排版内部单元：空格、单字（CJK/emoji/标点）、或连续拉丁/数字词。
class _Unit {
  _Unit(this.glyphs, {this.isWord = false});
  final List<(String, ScriptType)> glyphs;
  final bool isWord;
}

/// 纯 Dart 排版引擎。
class ScriptLayoutEngine {
  /// 创建排版引擎。
  const ScriptLayoutEngine({this.metrics = defaultGlyphWidth});

  /// 字形宽度度量（默认启发式）。
  final GlyphMetrics metrics;

  /// 把 [sentence] 排版为 [ScriptLayout]。
  ///
  /// - 按脚本分段：CJK/emoji/标点逐字断行，拉丁/数字按词（空格分隔）断行；
  /// - 当前行累计宽度超过 [ScriptLayoutOptions.maxWidth] 时换到下一行；
  /// - [ScriptLayout.lineBreaks] 为每行首个字形在 [ScriptLayout.glyphs] 的索引。
  ScriptLayout layout(String sentence, ScriptLayoutOptions options) {
    if (sentence.isEmpty) {
      return const ScriptLayout(
        glyphs: [],
        lineBreaks: [],
        bounds: ScriptBounds.empty,
      );
    }

    // 1. 切成单元。
    final units = <_Unit>[];
    for (final cp in sentence.runes) {
      final ch = String.fromCharCode(cp);
      final st = classify(ch);
      // 空格与 emoji 都不产字形：空格作为断行点，emoji 直接跳过
      // （见方案测试矩阵「emoji/空格跳过」；emoji 占位框为后续 M0 外能力）。
      if (st == ScriptType.space || st == ScriptType.emoji) {
        units.add(_Unit(const [])); // 无字形单元，仅允许断行
        continue;
      }
      if (st == ScriptType.cjk ||
          st == ScriptType.punctuation ||
          st == ScriptType.unknown) {
        units.add(_Unit([(ch, st)]));
      } else {
        // 拉丁/数字：并入当前词单元。
        if (units.isNotEmpty && units.last.isWord) {
          units.last.glyphs.add((ch, st));
        } else {
          units.add(_Unit([(ch, st)], isWord: true));
        }
      }
    }

    // 2. 逐单元放置，超宽换行。
    double x = 0;
    var line = 0;
    final glyphs = <LaidOutGlyph>[];
    final lineBreaks = [0];
    var maxRight = 0.0;
    for (final unit in units) {
      if (unit.glyphs.isEmpty) continue; // 空格单元：断行点
      final unitWidth = unit.glyphs.fold<double>(
        0,
        (sum, g) => sum + metrics(g.$1, g.$2, options),
      );
      if (x + unitWidth > options.maxWidth && x > 0) {
        x = 0;
        line++;
        lineBreaks.add(glyphs.length);
      }
      for (final g in unit.glyphs) {
        final gw = metrics(g.$1, g.$2, options);
        glyphs.add(
          LaidOutGlyph(
            char: g.$1,
            script: g.$2,
            x: x,
            line: line,
            topY: line * options.lineHeight,
          ),
        );
        x += gw;
        if (x > maxRight) maxRight = x;
      }
    }

    final bounds = ScriptBounds(
      left: 0,
      top: 0,
      right: maxRight,
      bottom: (line + 1) * options.lineHeight,
    );
    return ScriptLayout(glyphs: glyphs, lineBreaks: lineBreaks, bounds: bounds);
  }
}
