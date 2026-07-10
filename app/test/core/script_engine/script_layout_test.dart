import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/script_engine/script_layout.dart';
import 'package:moling_app/core/script_engine/script_layout_options.dart';

void main() {
  const options = ScriptLayoutOptions(
    maxWidth: 200,
    fontSize: 32,
    lineHeight: 40,
  );

  group('ScriptLayoutEngine', () {
    test('classify 区分脚本类型', () {
      expect(classify('你'), ScriptType.cjk);
      expect(classify('龘'), ScriptType.cjk);
      expect(classify('H'), ScriptType.latin);
      expect(classify('5'), ScriptType.digit);
      expect(classify('，'), ScriptType.punctuation);
      expect(classify('。'), ScriptType.punctuation);
      expect(classify(' '), ScriptType.space);
      expect(classify('😊'), ScriptType.emoji);
    });

    test('CJK 逐字断行，超宽换行', () {
      final layout = const ScriptLayoutEngine().layout(
        '一二三四五六七八九十',
        options,
      );
      // maxWidth=200，字号 32 → 每行约 6 字（6*32=192<200，7*32=224>200）。
      expect(layout.lineBreaks.length, greaterThanOrEqualTo(2));
      expect(layout.lineBreaks.first, 0);
      // 每行首个字形索引递增且合法。
      for (var i = 0; i < layout.lineBreaks.length; i++) {
        expect(layout.lineBreaks[i], lessThan(layout.glyphs.length));
        if (i > 0) {
          expect(layout.lineBreaks[i], greaterThan(layout.lineBreaks[i - 1]));
        }
      }
      // 行号从 0 连续递增。
      for (var i = 1; i < layout.glyphs.length; i++) {
        final prev = layout.glyphs[i - 1];
        final cur = layout.glyphs[i];
        expect(cur.line, anyOf(prev.line, prev.line + 1));
      }
    });

    test('拉丁词按词断行，不拆词', () {
      final layout = const ScriptLayoutEngine().layout(
        'Hello world this is a long sentence',
        const ScriptLayoutOptions(maxWidth: 120, fontSize: 32, lineHeight: 40),
      );
      expect(layout.lineBreaks.length, greaterThanOrEqualTo(2));
      // 任意字形索引都在合法范围。
      for (final b in layout.lineBreaks) {
        expect(b, lessThan(layout.glyphs.length));
      }
    });

    test('空串返回空布局', () {
      final layout = const ScriptLayoutEngine().layout('', options);
      expect(layout.glyphs, isEmpty);
      expect(layout.lineBreaks, isEmpty);
    });

    test('emoji 与空格不产出字形，不崩溃', () {
      final layout = const ScriptLayoutEngine().layout('hi 😊 you', options);
      expect(
        layout.glyphs.where((g) => g.script == ScriptType.emoji).isEmpty,
        isTrue,
      );
      expect(
        layout.glyphs.where((g) => g.script == ScriptType.space).isEmpty,
        isTrue,
      );
      expect(layout.glyphs.isNotEmpty, isTrue);
    });
  });
}
