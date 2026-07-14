import 'dart:io';
import 'package:t01_stroke_data/hanzi_stroke_data.dart';

/// 生成逐句可读的 SVG 预览（总架构师第一轮终审返工项 1c：
/// 旧版把 20 句全部叠画进同一 SVG 且每句 Y 从头开始，完全不可读）。
///
/// 输出：
/// - `assets/preview/sentence-XX.svg`：每句一个独立 SVG，供人工笔顺核对；
/// - `assets/output.svg`：总览，各句按自身排版高度垂直堆叠，不重叠；
/// - stdout：逐句笔画数/耗时/缺字列表（缺字显式暴露，不静默替换）。
void main() {
  const dataDir = 'assets/data';
  const maxWidth = 700.0;
  final corpus = File('assets/spike-corpus.txt').readAsStringSync();
  final sentences = corpus
      .split('\n')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  final previewDir = Directory('assets/preview');
  if (previewDir.existsSync()) previewDir.deleteSync(recursive: true);
  previewDir.createSync(recursive: true);

  print('Loaded ${sentences.length} sentences.');
  var totalStrokes = 0;
  var totalPrepMs = 0.0;
  final allMissing = <String>[];
  final stacked = <SpiritStroke>[];
  var stackY = 20.0;
  final stopwatch = Stopwatch()..start();

  for (var i = 0; i < sentences.length; i++) {
    final sentence = sentences[i];
    stopwatch.reset();
    final result =
        layoutTextWithDiagnostics(sentence, dataDir, maxWidth: maxWidth);
    final elapsed = stopwatch.elapsedMicroseconds / 1000;
    totalPrepMs += elapsed;
    totalStrokes += result.strokes.length;
    allMissing.addAll(result.missingCharacters);

    final missingNote = result.missingCharacters.isEmpty
        ? ''
        : '  MISSING: ${result.missingCharacters.join(' ')}';
    print('  ${result.renderedCharCount} chars / '
        '${result.strokes.length} strokes / '
        '${elapsed.toStringAsFixed(2)} ms: $sentence$missingNote');

    // 每句独立 SVG（人工笔顺核对入口）：用更大字号重排一遍，
    // 笔画序号（蓝色小字）在浏览器中逐笔可读。
    final big = layoutTextWithDiagnostics(
      sentence,
      dataDir,
      charSize: 112,
      lineHeight: 140,
      letterSpacing: 20,
      maxWidth: 1100,
    );
    final numbered = i + 1;
    final name = 'sentence-${numbered.toString().padLeft(2, '0')}.svg';
    final shifted = big.strokes
        .map((s) => SpiritStroke(
              s.points.map((p) => p.translate(0, 24)).toList(),
              width: s.width,
              durationMs: s.durationMs,
              isPlaceholder: s.isPlaceholder,
            ))
        .toList();
    File('assets/preview/$name').writeAsStringSync(
      renderSvg(
        shifted,
        width: 1140,
        height: (big.layoutHeight + 48).toInt(),
        numberStrokes: true,
      ),
    );

    // 总览：按句垂直堆叠，各句占用自己的排版高度。
    for (final s in result.strokes) {
      stacked.add(SpiritStroke(
        s.points.map((p) => p.translate(0, stackY)).toList(),
        width: s.width,
        durationMs: s.durationMs,
        isPlaceholder: s.isPlaceholder,
      ));
    }
    stackY += result.layoutHeight + 24;
  }

  print('');
  print('Total strokes: $totalStrokes');
  print('Average prep time: '
      '${(totalPrepMs / sentences.length).toStringAsFixed(2)} ms/sentence');
  print(allMissing.isEmpty
      ? 'Missing characters: none'
      : 'Missing characters (${allMissing.length}): ${allMissing.join(' ')}');

  final svg = renderSvg(
    stacked,
    width: maxWidth.toInt() + 40,
    height: (stackY + 20).toInt(),
  );
  File('assets/output.svg').writeAsStringSync(svg);
  print('Wrote stacked preview to assets/output.svg');
  print('Wrote per-sentence previews to assets/preview/sentence-01..'
      '${sentences.length.toString().padLeft(2, '0')}.svg');
}
