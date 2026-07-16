/// 墨占求签算法测试：确定性、覆盖度、签文库完整性。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/divination/fortune_sticks.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/stroke.dart';

Stroke _stroke(List<(double, double)> pts) => Stroke(
      points: [
        for (final (x, y) in pts)
          StrokePoint(
            x: x,
            y: y,
            timestampUs: 0,
            pressure: 1,
            width: 2,
            tool: InputTool.finger,
          ),
      ],
    );

void main() {
  group('签文库', () {
    test('共 24 支，编号连续，等第分布正确', () {
      expect(FortuneSticks.all, hasLength(24));
      for (var i = 0; i < 24; i++) {
        expect(FortuneSticks.all[i].number, i + 1);
        expect(FortuneSticks.all[i].poem, hasLength(2));
        expect(FortuneSticks.all[i].poem.every((l) => l.isNotEmpty), isTrue);
        expect(FortuneSticks.all[i].interpretation, isNotEmpty);
      }
      final byGrade = <String, int>{};
      for (final f in FortuneSticks.all) {
        byGrade[f.grade] = (byGrade[f.grade] ?? 0) + 1;
      }
      expect(byGrade, {
        '上上': 2,
        '上吉': 5,
        '中吉': 7,
        '中平': 8,
        '下下': 2,
      });
    });
  });

  group('墨占起卦', () {
    final strokesA = [
      _stroke([(10, 10), (20, 30), (35, 60)]),
      _stroke([(50, 12), (80, 12)]),
    ];
    final day = DateTime(2026, 7, 16);

    test('确定性：同笔迹同日必得同签（一事不二占）', () {
      final f1 = FortuneSticks.pick(strokes: strokesA, date: day);
      final f2 = FortuneSticks.pick(strokes: strokesA, date: day);
      expect(f1.number, f2.number);
    });

    test('日期入种：同笔迹跨多日会得到不同签', () {
      final numbers = <int>{};
      for (var d = 1; d <= 40; d++) {
        numbers.add(
          FortuneSticks.pick(
            strokes: strokesA,
            date: DateTime(2026).add(Duration(days: d)),
          ).number,
        );
      }
      expect(numbers.length, greaterThan(5),
          reason: '40 天内应命中多支不同的签');
    });

    test('笔迹入种：不同字迹同日会得到不同签', () {
      final numbers = <int>{};
      for (var i = 0; i < 40; i++) {
        final strokes = [
          _stroke([(10.0 + i, 10), (20.0 + i * 2, 30 + i.toDouble())]),
        ];
        numbers.add(FortuneSticks.pick(strokes: strokes, date: day).number);
      }
      expect(numbers.length, greaterThan(5));
    });

    test('全部 24 支均可达（遍历种子空间）', () {
      final numbers = <int>{};
      for (var i = 0; i < 2000 && numbers.length < 24; i++) {
        final strokes = [
          _stroke([
            (i.toDouble(), (i * 7 % 300).toDouble()),
            ((i * 3 % 200).toDouble(), (i * 11 % 400).toDouble()),
          ]),
        ];
        numbers.add(
          FortuneSticks.pick(
            strokes: strokes,
            date: DateTime(2026).add(Duration(days: i % 365)),
          ).number,
        );
      }
      expect(numbers, hasLength(24), reason: '所有签都应能被抽到');
    });

    test('空白页也可起卦（无字之问）', () {
      final f = FortuneSticks.pick(strokes: const [], date: day);
      expect(f.number, inInclusiveRange(1, 24));
    });
  });
}
