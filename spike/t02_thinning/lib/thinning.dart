/// Riddle `script.rs` 手写合成管线（栅格化 -> Zhang-Suen 细化 -> 追踪）的 Dart 核心。
/// 当前为 M0 T0.2 的验证实现；栅格化依赖 Flutter 的 offscreen canvas 或外部字体包。
library;

import 'package:collection/collection.dart';

/// 二值化后的文字行掩码。
class RasterizedLine {
  final int width;
  final int height;
  /// row-major，true 表示有墨。
  final List<bool> mask;

  RasterizedLine(this.width, this.height, this.mask) {
    assert(mask.length == width * height);
  }

  RasterizedLine clone() =>
      RasterizedLine(width, height, List<bool>.from(mask));
}

/// 沿骨架的一个有序笔迹。
class SpiritStroke {
  final List<(int, int)> points;
  final double width;
  final int durationMs;

  const SpiritStroke(this.points, {this.width = 3.0, this.durationMs = 400});
}

/// Zhang-Suen 细化：将掩码收缩为 1px 骨架。
void thin(RasterizedLine line) {
  final w = line.width;
  final h = line.height;
  int idx(int x, int y) => y * w + x;

  while (true) {
    var changed = false;
    for (var phase = 0; phase < 2; phase++) {
      final toClear = <int>[];
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          if (!line.mask[idx(x, y)]) continue;
          final p = [
            line.mask[idx(x, y - 1)], // N
            line.mask[idx(x + 1, y - 1)], // NE
            line.mask[idx(x + 1, y)], // E
            line.mask[idx(x + 1, y + 1)], // SE
            line.mask[idx(x, y + 1)], // S
            line.mask[idx(x - 1, y + 1)], // SW
            line.mask[idx(x - 1, y)], // W
            line.mask[idx(x - 1, y - 1)], // NW
          ];
          final b = p.where((v) => v).length;
          if (b < 2 || b > 6) continue;
          var a = 0;
          for (var i = 0; i < 8; i++) {
            if (!p[i] && p[(i + 1) % 8]) a++;
          }
          if (a != 1) continue;
          final (c1, c2) = phase == 0
              ? (!(p[0] && p[2] && p[4]), !(p[2] && p[4] && p[6]))
              : (!(p[0] && p[2] && p[6]), !(p[0] && p[4] && p[6]));
          if (c1 && c2) toClear.add(idx(x, y));
        }
      }
      if (toClear.isNotEmpty) {
        changed = true;
        for (final i in toClear) {
          line.mask[i] = false;
        }
      }
    }
    if (!changed) break;
  }
}

/// 从细化骨架追踪出有序笔画。
List<SpiritStroke> trace(RasterizedLine line, {double strokeWidth = 3.0}) {
  final w = line.width;
  final h = line.height;
  bool at(int x, int y) =>
      x >= 0 && y >= 0 && x < w && y < h && line.mask[y * w + x];

  List<(int, int)> neighbors(int x, int y) {
    final out = <(int, int)>[];
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (dx == 0 && dy == 0) continue;
        final nx = x + dx, ny = y + dy;
        if (at(nx, ny)) out.add((nx, ny));
      }
    }
    return out;
  }

  final visited = List<bool>.filled(w * h, false);
  void vis(int x, int y) => visited[y * w + x] = true;
  bool seen(int x, int y) => visited[y * w + x];

  final starts = <(int, int)>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (at(x, y) && neighbors(x, y).length == 1) starts.add((x, y));
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (at(x, y)) starts.add((x, y));
    }
  }

  final strokes = <SpiritStroke>[];
  for (final (sx, sy) in starts) {
    if (seen(sx, sy)) continue;
    final path = <(int, int)>[(sx, sy)];
    vis(sx, sy);
    var (cx, cy) = (sx, sy);
    while (true) {
      final next = neighbors(cx, cy)
          .firstWhereOrNull((p) => !seen(p.$1, p.$2));
      if (next == null) break;
      vis(next.$1, next.$2);
      path.add(next);
      (cx, cy) = next;
    }
    if (path.length >= 3) {
      strokes.add(SpiritStroke(path, width: strokeWidth));
    }
  }
  strokes.sort((a, b) {
    final minA = a.points.map((p) => p.$1).minOrNull ?? 0;
    final minB = b.points.map((p) => p.$1).minOrNull ?? 0;
    return minA.compareTo(minB);
  });
  return strokes;
}

/// 将骨架转成 ASCII 可视化，用于 CLI 调试。
String renderAscii(RasterizedLine line) {
  final buffer = StringBuffer();
  for (var y = 0; y < line.height; y++) {
    for (var x = 0; x < line.width; x++) {
      buffer.write(line.mask[y * line.width + x] ? '#' : '.');
    }
    buffer.writeln();
  }
  return buffer.toString();
}
