/// Zhang-Suen 细化与骨架追踪（纯 Dart 移植自 `references/Riddle/riddle/src/script.rs`）。
///
/// 本文件只负责「栅格化之后」的纯算法部分：
/// `thinRasterized` 把二值掩码收缩成 1px 骨架，
/// `traceRasterized` 把骨架追踪成有序 `SpiritStroke`。
/// 栅格化（字体 → 掩码）由调用方注入（见 [GlyphRasterizer]），不在此处。
library;

import 'package:moling_app/core/script_engine/script_result.dart';

/// 对 [line] 的二值掩码原地执行 Zhang-Suen 细化，收缩为 1px 骨架。
///
/// 算法与 `script.rs::thin` 1:1 对应：双相位迭代，直到不再变化。
/// 掩码以 [RasterizedLine.pixels]（0 = 透明，非 0 = 墨迹）表示。
void thinRasterized(RasterizedLine line) {
  final w = line.width;
  final h = line.height;
  final px = line.pixels;
  int idx(int x, int y) => y * w + x;
  bool ink(int x, int y) => px[idx(x, y)] != 0;

  while (true) {
    var changed = false;
    for (var phase = 0; phase < 2; phase++) {
      final toClear = <int>[];
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          if (!ink(x, y)) continue;
          // 8 邻域：N, NE, E, SE, S, SW, W, NW
          final p = <bool>[
            ink(x, y - 1),
            ink(x + 1, y - 1),
            ink(x + 1, y),
            ink(x + 1, y + 1),
            ink(x, y + 1),
            ink(x - 1, y + 1),
            ink(x - 1, y),
            ink(x - 1, y - 1),
          ];
          final b = p.where((v) => v).length;
          if (b < 2 || b > 6) continue;
          var a = 0;
          for (var i = 0; i < 8; i++) {
            if (!p[i] && p[(i + 1) % 8]) a++;
          }
          if (a != 1) continue;
          final c1 = phase == 0
              ? !(p[0] && p[2] && p[4])
              : !(p[0] && p[2] && p[6]);
          final c2 = phase == 0
              ? !(p[2] && p[4] && p[6])
              : !(p[0] && p[4] && p[6]);
          if (c1 && c2) toClear.add(idx(x, y));
        }
      }
      if (toClear.isNotEmpty) {
        changed = true;
        for (final i in toClear) {
          px[i] = 0;
        }
      }
    }
    if (!changed) break;
  }
}

/// 从细化后的骨架追踪出有序笔画。
///
/// 端点（度数 1）优先作为起点，8-邻域贪心遍历，最后按笔画最小 x 排序，
/// 使动画像手一样从左到右书写。与 `script.rs::trace` 逻辑一致。
/// 少于 3 个点的路径视为噪声丢弃。
List<SpiritStroke> traceRasterized(
  RasterizedLine line, {
  double strokeWidth = 3.0,
  int durationMs = 300,
}) {
  final w = line.width;
  final h = line.height;
  final px = line.pixels;
  bool at(int x, int y) =>
      x >= 0 && y >= 0 && x < w && y < h && px[y * w + x] != 0;

  List<List<int>> neighbors(int x, int y) {
    final out = <List<int>>[];
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (dx == 0 && dy == 0) continue;
        final nx = x + dx;
        final ny = y + dy;
        if (at(nx, ny)) out.add([nx, ny]);
      }
    }
    return out;
  }

  final visited = List<bool>.filled(w * h, false);
  void vis(int x, int y) => visited[y * w + x] = true;
  bool seen(int x, int y) => visited[y * w + x];

  // 起点：先收集端点，再收集任何残余像素（环）。
  final starts = <List<int>>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (at(x, y) && neighbors(x, y).length == 1) starts.add([x, y]);
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (at(x, y)) starts.add([x, y]);
    }
  }

  final strokes = <SpiritStroke>[];
  for (final start in starts) {
    final sx = start[0];
    final sy = start[1];
    if (seen(sx, sy)) continue;
    final path = <SpiritPoint>[SpiritPoint(sx.toDouble(), sy.toDouble())];
    vis(sx, sy);
    var cx = sx;
    var cy = sy;
    while (true) {
      List<int>? next;
      for (final n in neighbors(cx, cy)) {
        if (!seen(n[0], n[1])) {
          next = n;
          break;
        }
      }
      if (next == null) break;
      vis(next[0], next[1]);
      path.add(SpiritPoint(next[0].toDouble(), next[1].toDouble()));
      cx = next[0];
      cy = next[1];
    }
    if (path.length >= 3) {
      strokes.add(
        SpiritStroke(points: path, width: strokeWidth, durationMs: durationMs),
      );
    }
  }

  strokes.sort((a, b) {
    var minA = double.infinity;
    for (final p in a.points) {
      if (p.x < minA) minA = p.x;
    }
    var minB = double.infinity;
    for (final p in b.points) {
      if (p.x < minB) minB = p.x;
    }
    return minA.compareTo(minB);
  });
  return strokes;
}
