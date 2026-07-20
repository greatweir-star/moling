/// 饮墨三幕视觉渲染探针（非回归测试）：以固定 drinkProgress 值离屏渲染
/// InkPainter，导出 PNG 供人工/视觉核查设计效果。不依赖模拟器时序，
/// 在宿主机 Skia 软渲染下确定性产出，规避 adb 截屏与动画时序的竞态。
///
/// 运行：`flutter test test/presentation/ink_painter_drink_render_test.dart`
/// 产物：/private/tmp/.../scratchpad/render/frame-XX.png（见 kOutDir）
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/presentation/ink_painter.dart';

const kOutDir =
    '/private/tmp/claude-501/-Users-a1-6-projects-moling/18395913-0235-4312-8965-0ea31904cbc1/scratchpad/render';

const kWidth = 900.0;
const kHeight = 500.0;

StrokePoint _p(double x, double y) => StrokePoint(
      x: x,
      y: y,
      timestampUs: 0,
      pressure: 1,
      width: 4,
      tool: InputTool.finger,
    );

/// 近似 QA 时段写的五笔（对角/横/竖/斜/长横），跨度足够看清吸饮层次。
List<Stroke> _sampleStrokes() => [
      Stroke(points: [_p(60, 40), _p(110, 140)]),
      Stroke(points: [_p(170, 60), _p(320, 60)]),
      Stroke(points: [_p(420, 30), _p(420, 150)]),
      Stroke(points: [_p(470, 60), _p(560, 140)]),
      Stroke(points: [_p(60, 220), _p(560, 230)]),
    ];

Future<Uint8List> _renderFrame(double t) async {
  final progress = ValueNotifier<double>(t);
  final painter = InkPainter(
    strokes: _sampleStrokes(),
    current: const [],
    repaint: progress,
    drinkProgress: progress,
  );
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  // 羊皮纸底色，贴近真实纸面观感。
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, kWidth, kHeight),
    Paint()..color = const Color(0xFFEDE0C4),
  );
  painter.paint(canvas, const Size(kWidth, kHeight));
  final picture = recorder.endRecording();
  final image = await picture.toImage(kWidth.toInt(), kHeight.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render drink-progress frames for visual QA', () async {
    final dir = Directory(kOutDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);

    // 覆盖三幕关键时刻：唤醒起/中/末，吸饮多点，归寂起/中/末。
    const samples = <String, double>{
      '00-still': 0.0,
      '01-wake-start': 0.02,
      '02-wake-mid': 0.07,
      '03-wake-end': 0.14,
      '04-sip-early': 0.25,
      '05-sip-quarter': 0.40,
      '06-sip-half': 0.55,
      '07-sip-threeq': 0.70,
      '08-sip-late': 0.82,
      '09-sip-end': 0.88,
      '10-dissolve-start': 0.90,
      '11-dissolve-mid': 0.95,
      '12-dissolve-end': 0.99,
    };

    for (final entry in samples.entries) {
      final bytes = await _renderFrame(entry.value);
      File('$kOutDir/frame-${entry.key}.png').writeAsBytesSync(bytes);
    }
    // 视觉核查探针需要直达终端输出产物路径，print 即为目的。
    // ignore: avoid_print
    print('wrote ${samples.length} frames to $kOutDir');
  });
}
