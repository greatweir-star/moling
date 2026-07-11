/// 基于 Flutter `dart:ui` 的字形栅格化实现（presentation 层）。
///
/// 用离屏 [ui.Paragraph] 把单个字符绘制成位图，再按 alpha 阈值生成
/// 0/1 二值掩码。字体文件缺失时 Flutter 自动 fallback 到平台默认字体，
/// 不会抛异常；无墨迹时返回全 0 掩码（供引擎判缺字降级）。
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:moling_app/core/script_engine/script_result.dart';

/// 基于 Flutter `dart:ui` 离屏绘制的 [GlyphRasterizer]。
class FlutterGlyphRasterizer implements GlyphRasterizer {
  /// 创建字形栅格器。
  const FlutterGlyphRasterizer();

  @override
  Future<RasterizedLine> rasterize(
    String glyph, {
    required String fontId,
    required double fontSize,
  }) async {
    // 字体缺失时 Flutter 自动 fallback，无需额外处理；任何异常都降级为
    // 全 0 掩码，交由上层引擎判缺字。
    try {
      final paragraph = _buildParagraph(glyph, fontId, fontSize);
      final width = paragraph.maxIntrinsicWidth.ceil().clamp(1, 100000);
      final height = paragraph.height.ceil().clamp(1, 100000);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawParagraph(paragraph, ui.Offset.zero);
      final image = await recorder
          .endRecording()
          .toImage(width, height);
      final rgba = await image.toByteData();
      if (rgba == null) {
        return RasterizedLine(
          width: width,
          height: height,
          pixels: Uint8List(width * height),
        );
      }
      final pixels = _toMask(rgba);
      return RasterizedLine(
        width: width,
        height: height,
        pixels: pixels,
      );
    } on Object {
      const w = 1;
      return RasterizedLine(
        width: w,
        height: w,
        pixels: Uint8List(w * w),
      );
    }
  }

  /// 构造带指定字族的离屏段落。
  ui.Paragraph _buildParagraph(
    String glyph,
    String fontId,
    double fontSize,
  ) {
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        fontFamily: fontId,
        fontSize: fontSize,
      ),
    );
    builder.pushStyle(
      ui.TextStyle(fontFamily: fontId, fontSize: fontSize),
    );
    builder.addText(glyph);
    final paragraph = builder.build();
    paragraph.layout(const ui.ParagraphConstraints(width: 10000));
    return paragraph;
  }

  /// 按 alpha 阈值把 RGBA 字节转为 0/1 掩码。
  Uint8List _toMask(ByteData rgba) {
    final bytes = rgba.buffer.asUint8List();
    final len = bytes.length ~/ 4;
    final out = Uint8List(len);
    for (var i = 0; i < len; i++) {
      // alpha 通道在每像素第 4 字节；阈值 16 过滤抗锯齿噪点。
      out[i] = bytes[i * 4 + 3] > 16 ? 1 : 0;
    }
    return out;
  }
}
