import 'package:t02_thinning/thinning.dart';

void main() {
  // 一个 synthetic 的“H”形掩码，演示 Zhang-Suen 细化与追踪。
  final line = RasterizedLine(11, 9, List<bool>.filled(99, false));
  for (var y = 1; y < 8; y++) {
    line.mask[y * 11 + 1] = true;
    line.mask[y * 11 + 9] = true;
  }
  for (var x = 1; x < 10; x++) {
    line.mask[4 * 11 + x] = true;
  }

  print('Before thinning:');
  print(renderAscii(line));

  thin(line);
  final strokes = trace(line);

  print('After thinning (${strokes.length} strokes):');
  print(renderAscii(line));
  for (var i = 0; i < strokes.length; i++) {
    print('Stroke $i: ${strokes[i].points.length} points');
  }
}
