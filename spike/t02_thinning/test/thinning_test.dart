import 'package:test/test.dart';
import 'package:t02_thinning/thinning.dart';

RasterizedLine _makeMask(int width, int height, void Function(List<bool>) fill) {
  final mask = List<bool>.filled(width * height, false);
  fill(mask);
  return RasterizedLine(width, height, mask);
}

void main() {
  group('Zhang-Suen thinning', () {
    test('horizontal line is preserved', () {
      final line = _makeMask(10, 1, (m) {
        for (var i = 0; i < 10; i++) m[i] = true;
      });
      thin(line);
      expect(line.mask.where((v) => v).length, 10);
    });

    test('vertical line is preserved', () {
      final line = _makeMask(1, 10, (m) {
        for (var i = 0; i < 10; i++) m[i] = true;
      });
      thin(line);
      expect(line.mask.where((v) => v).length, 10);
    });

    test('solid square is thinned to cross-like skeleton', () {
      final line = _makeMask(7, 7, (m) {
        for (var y = 1; y < 6; y++) {
          for (var x = 1; x < 6; x++) {
            m[y * 7 + x] = true;
          }
        }
      });
      thin(line);
      final count = line.mask.where((v) => v).length;
      expect(count, lessThan(25));
      expect(count, greaterThan(0));
    });

    test('golden H shape skeleton', () {
      final line = _makeMask(11, 9, (m) {
        for (var y = 1; y < 8; y++) {
          m[y * 11 + 1] = true; // left vertical
          m[y * 11 + 9] = true; // right vertical
        }
        for (var x = 1; x < 10; x++) {
          m[4 * 11 + x] = true; // crossbar
        }
      });
      thin(line);
      final strokes = trace(line);
      // Expect roughly three strokes: left vertical, crossbar, right vertical.
      expect(strokes.length, greaterThanOrEqualTo(2));
      final totalPoints = strokes.fold<int>(0, (s, st) => s + st.points.length);
      expect(totalPoints, greaterThan(10));
      // Golden check: the skeleton should be thin (no 2x2 block remains).
      for (var y = 0; y < line.height - 1; y++) {
        for (var x = 0; x < line.width - 1; x++) {
          final block = [
            line.mask[y * line.width + x],
            line.mask[y * line.width + x + 1],
            line.mask[(y + 1) * line.width + x],
            line.mask[(y + 1) * line.width + x + 1],
          ];
          expect(block.where((v) => v).length, lessThan(4),
              reason: 'no 2x2 ink block should remain after thinning');
        }
      }
    });

    test('trace returns strokes sorted left-to-right', () {
      final line = _makeMask(15, 3, (m) {
        // two vertical strokes separated by a gap
        for (var y = 0; y < 3; y++) {
          m[y * 15 + 2] = true;
          m[y * 15 + 12] = true;
        }
      });
      final strokes = trace(line);
      expect(strokes.length, 2);
      final left = strokes[0].points.map((p) => p.$1).reduce((a, b) => a < b ? a : b);
      final right = strokes[1].points.map((p) => p.$1).reduce((a, b) => a < b ? a : b);
      expect(left, lessThan(right));
    });
  });
}
