import 'dart:io';
import 'dart:math' as math;

import 'package:t01_stroke_data/hanzi_stroke_data.dart';
import 'package:test/test.dart';

void main() {
  const dataDir = 'assets/data';

  test('all corpus sentences can be laid out', () {
    final corpus = File('assets/spike-corpus.txt').readAsStringSync();
    final sentences = corpus
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    expect(sentences.length, 20);

    for (final sentence in sentences) {
      final strokes = layoutText(sentence, dataDir, maxWidth: 700);
      expect(strokes, isNotEmpty, reason: 'sentence: $sentence');
    }
  });

  test('common 3500 coverage >= 99% against data index', () {
    final common = File('assets/common3500.txt').readAsStringSync().split('').toSet();
    final index = File('assets/data-index.txt')
        .readAsStringSync()
        .split('\n')
        .where((s) => s.isNotEmpty)
        .toSet();
    final covered = common.intersection(index).length;
    final coverage = covered / common.length;
    print('Common chars: ${common.length}, covered: $covered, coverage: ${(coverage * 100).toStringAsFixed(2)}%');
    expect(coverage, greaterThanOrEqualTo(0.99));
  });

  test('per-sentence prep time <= 100ms', () {
    final sentences = File('assets/spike-corpus.txt')
        .readAsStringSync()
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (final sentence in sentences) {
      final stopwatch = Stopwatch()..start();
      layoutText(sentence, dataDir, maxWidth: 700);
      stopwatch.stop();
      expect(stopwatch.elapsedMicroseconds, lessThan(100 * 1000),
          reason: 'sentence "$sentence" exceeded 100ms');
    }
  });

  // ===== 返工项 1a：Y 轴翻转 =====
  test('Y axis is flipped: 三 first stroke (top bar) renders above last stroke',
      () {
    // makemeahanzi 数据 Y 向上：首笔（上横）raw y 最大。
    // 翻转正确时，排版后首笔的屏幕 y 应小于末笔（屏幕 Y 向下）。
    final result = layoutTextWithDiagnostics('三', dataDir);
    expect(result.missingCharacters, isEmpty);
    expect(result.strokes.length, 3);
    final firstAvgY = _avgY(result.strokes.first);
    final lastAvgY = _avgY(result.strokes.last);
    expect(firstAvgY, lessThan(lastAvgY),
        reason: '首笔（上横）应在末笔（下横）上方，否则字形上下镜像');
  });

  // ===== 返工项 1b：em 方格缩放，扁字不被 bbox 放大、偏移不进排版 =====
  test('em-square scaling: 一 stays flat and inside its cell', () {
    const charSize = 64.0;
    const letterSpacing = 12.0;
    final result = layoutTextWithDiagnostics('一', dataDir,
        charSize: charSize, letterSpacing: letterSpacing);
    expect(result.missingCharacters, isEmpty);
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    for (final s in result.strokes) {
      for (final p in s.points) {
        minX = math.min(minX, p.x);
        maxX = math.max(maxX, p.x);
        minY = math.min(minY, p.y);
        maxY = math.max(maxY, p.y);
      }
    }
    // 横的高度差应远小于字号（旧 bbox 缩放会把"一"放大到整格）。
    expect(maxY - minY, lessThan(charSize * 0.2),
        reason: '"一"应保持扁平，不被 bbox 缩放放大');
    // 字形应落在自己的 em 格子内（含起始 letterSpacing 偏移）。
    expect(minX, greaterThanOrEqualTo(letterSpacing));
    expect(maxX, lessThanOrEqualTo(letterSpacing + charSize));
    expect(minY, greaterThanOrEqualTo(0));
    expect(maxY, lessThanOrEqualTo(charSize));
  });

  test('adjacent characters do not overlap horizontally', () {
    final single = layoutTextWithDiagnostics('好', dataDir);
    final pair = layoutTextWithDiagnostics('好好', dataDir);
    expect(pair.missingCharacters, isEmpty);
    // 第二个"好"的全部笔画数 = 单字笔画数；第二字所有 X 应大于第一字最大 X 减少量容差。
    final n = single.strokes.length;
    expect(pair.strokes.length, n * 2);
    final firstMaxX = pair.strokes
        .take(n)
        .expand((s) => s.points)
        .map((p) => p.x)
        .reduce(math.max);
    final secondMinX = pair.strokes
        .skip(n)
        .expand((s) => s.points)
        .map((p) => p.x)
        .reduce(math.min);
    expect(secondMinX, greaterThan(firstMaxX - 1),
        reason: '相邻字不得叠画（偏移带进排版的回归）');
  });

  // ===== 返工项 2：缺字显式化，绝不静默替换 =====
  test('missing character is explicit: marker strokes + missing list', () {
    // 龘 不在 107 字演示数据包中。
    final result = layoutTextWithDiagnostics('龘', dataDir);
    expect(result.missingCharacters, ['龘']);
    expect(result.strokes, isNotEmpty);
    expect(result.strokes.every((s) => s.isPlaceholder), isTrue,
        reason: '缺字只能画占位标记，不得替换为任何真实字形');
  });

  test('missing list preserves order and duplicates', () {
    final result = layoutTextWithDiagnostics('龘一龘', dataDir);
    expect(result.missingCharacters, ['龘', '龘']);
    // "一"仍正常渲染（非占位笔画存在）。
    expect(result.strokes.any((s) => !s.isPlaceholder), isTrue);
    expect(result.renderedCharCount, 3);
  });

  // ===== 返工项 4：characters 包，扩展 B 区 surrogate pair 不碎裂 =====
  test('supplementary-plane hanzi is one grapheme, reported missing intact',
      () {
    // 𠮷 (U+20BB7) 是扩展 B 区汉字，UTF-16 下为 surrogate pair。
    final result = layoutTextWithDiagnostics('𠮷', dataDir);
    expect(result.missingCharacters, ['𠮷'],
        reason: 'surrogate pair 不得被按码元切碎');
    expect(result.renderedCharCount, 1);
  });

  // ===== 返工项 1c：逐句分页由 layoutHeight 支撑 =====
  test('layoutHeight grows with wrapping', () {
    final short = layoutTextWithDiagnostics('好', dataDir, maxWidth: 700);
    final long = layoutTextWithDiagnostics('好' * 30, dataDir, maxWidth: 700);
    expect(long.layoutHeight, greaterThan(short.layoutHeight),
        reason: '换行后总高度应增长，供逐句 SVG 分页使用');
  });
}

double _avgY(SpiritStroke s) =>
    s.points.map((p) => p.y).reduce((a, b) => a + b) / s.points.length;
