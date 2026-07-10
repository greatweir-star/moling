import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/script_engine/script_result.dart';
import 'package:moling_app/core/script_engine/thinning.dart';

/// 构造二值掩码：`rows[col]=true` 表示有墨。
RasterizedLine buildMask(int width, int height, List<(int, int)> ink) {
  final px = Uint8List(width * height);
  for (final (x, y) in ink) {
    px[y * width + x] = 1;
  }
  return RasterizedLine(width: width, height: height, pixels: px);
}

int inkCount(RasterizedLine line) =>
    line.pixels.where((int p) => p != 0).length;

void main() {
  group('Zhang-Suen thinning + trace (port of script.rs)', () {
    test('保留单条竖线（1px 厚不变细）', () {
      final ink = <(int, int)>[];
      for (var y = 1; y < 9; y++) {
        ink.add((3, y));
      }
      final line = buildMask(7, 11, ink);
      thinRasterized(line);
      // 竖线本就 1px 厚，细化后墨点数目不变。
      expect(inkCount(line), 8);
      final strokes = traceRasterized(line);
      expect(strokes, hasLength(1));
      expect(strokes.first.points.length, 8);
    });

    test('golden: H 形细化后墨点 = 21，追踪 3 笔共 21 点', () {
      // 与 spike/t02_thinning 的 golden H 完全一致。
      final ink = <(int, int)>[];
      for (var y = 1; y <= 7; y++) {
        ink.add((1, y));
        ink.add((9, y));
      }
      for (var x = 1; x <= 9; x++) {
        ink.add((x, 4));
      }
      final line = buildMask(11, 9, ink); // 21 墨点
      thinRasterized(line);
      expect(inkCount(line), 21);
      final strokes = traceRasterized(line);
      expect(strokes, hasLength(3));
      final total = strokes.fold(0, (s, st) => s + st.points.length);
      expect(total, 21); // 每个墨点恰好成为 1 个路径点
      // 笔画按最小 x 升序（左竖 → 横 → 右竖）。
      final mins = strokes
          .map(
            (st) => st.points.map((p) => p.x).reduce((a, b) => a < b ? a : b),
          )
          .toList();
      expect(mins[0] <= mins[1] && mins[1] <= mins[2], isTrue);
    });

    test('实心方块细化收缩（与 t02 golden 一致）', () {
      // Zhang-Suen 把实心方块收缩为中心单点（与 references/Riddle/riddle/src/script.rs
      // 及 spike/t02_thinning golden 行为一致：墨点 < 25 且 > 0）。
      final ink = <(int, int)>[];
      for (var y = 2; y <= 6; y++) {
        for (var x = 2; x <= 6; x++) {
          ink.add((x, y));
        }
      }
      final line = buildMask(9, 9, ink); // 5x5 实心
      thinRasterized(line);
      // 细化后墨点显著减少，但中心点保留（不为空）。
      expect(inkCount(line), lessThan(25));
      expect(inkCount(line), greaterThan(0));
    });
  });
}
