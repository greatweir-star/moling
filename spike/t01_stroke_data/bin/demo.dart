import 'dart:io';
import 'package:t01_stroke_data/hanzi_stroke_data.dart';

void main() {
  final dataDir = 'assets/data';
  final corpus = File('assets/spike-corpus.txt').readAsStringSync();
  final sentences = corpus
      .split('\n')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  print('Loaded ${sentences.length} sentences.');
  var totalStrokes = 0;
  var totalPrepMs = 0.0;
  final allStrokes = <SpiritStroke>[];
  final stopwatch = Stopwatch()..start();

  for (final sentence in sentences) {
    stopwatch.reset();
    final strokes = layoutText(sentence, dataDir, maxWidth: 700);
    final elapsed = stopwatch.elapsedMicroseconds / 1000;
    totalPrepMs += elapsed;
    totalStrokes += strokes.length;
    allStrokes.addAll(strokes);
    print('  ${sentence.length} chars / ${strokes.length} strokes / ${elapsed.toStringAsFixed(2)} ms: $sentence');
  }

  print('');
  print('Total strokes: $totalStrokes');
  print('Average prep time: ${(totalPrepMs / sentences.length).toStringAsFixed(2)} ms/sentence');

  final svg = renderSvg(allStrokes, width: 900, height: 1200);
  File('assets/output.svg').writeAsStringSync(svg);
  print('Wrote SVG preview to assets/output.svg');
}
