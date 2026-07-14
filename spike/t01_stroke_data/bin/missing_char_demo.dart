import 'dart:io';
import 'package:t01_stroke_data/hanzi_stroke_data.dart';

/// 缺字显式占位标记的视觉证据：'龘' 不在演示数据包，
/// 应画赭红色"框+斜线"占位标记，绝不静默替换为其他字。
void main() {
  final r = layoutTextWithDiagnostics('这个龘字缺失', 'assets/data');
  print('missing: ${r.missingCharacters}');
  final shifted = r.strokes
      .map((s) => SpiritStroke(
            s.points.map((p) => p.translate(0, 20)).toList(),
            width: s.width,
            durationMs: s.durationMs,
            isPlaceholder: s.isPlaceholder,
          ))
      .toList();
  File('assets/preview/missing-char-demo.svg').writeAsStringSync(
    renderSvg(shifted, width: 740, height: (r.layoutHeight + 40).toInt()),
  );
  print('wrote assets/preview/missing-char-demo.svg');
}
