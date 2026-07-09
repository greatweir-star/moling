import 'dart:io';
import 'package:test/test.dart';
import 'package:t01_stroke_data/hanzi_stroke_data.dart';

void main() {
  final dataDir = 'assets/data';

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
}
