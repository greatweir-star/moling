/// 页面栅格化接口（纯 Dart，不依赖 Flutter）。
///
/// 输入：平滑后的笔迹 [Stroke] 列表（v1 schema）。
/// 输出：PNG base64 字符串，长边约 1400px、保持纵横比、灰度（必要时保留透明
/// 背景）、体积目标 ≤300KB。
///
/// 抽象接口与数据模型定义在此；具体渲染（Flutter `PictureRecorder` /
/// `RepaintBoundary`）放到 `presentation/` 之后实现，避免在纯 Dart 层引入
/// Flutter 依赖。
library;

import 'package:moling_app/core/models/stroke.dart';

/// 页面栅格化请求。
class PageRasterRequest {
  /// 创建请求。
  const PageRasterRequest({
    required this.strokes,
    this.maxLongEdge = 1400,
    this.grayscale = true,
  });

  /// 平滑后的用户笔迹。
  final List<Stroke> strokes;

  /// 输出 PNG 长边像素上限（保持纵横比）。
  final int maxLongEdge;

  /// 是否输出灰度（默认 true；false 时保留透明背景）。
  final bool grayscale;
}

/// 页面栅格化结果。
class PageRasterResult {
  /// 创建结果。
  const PageRasterResult({
    required this.pngBase64,
    required this.width,
    required this.height,
  });

  /// PNG 的 base64 编码（不含 `data:` 前缀）。
  final String pngBase64;

  /// 输出宽度（像素）。
  final int width;

  /// 输出高度（像素）。
  final int height;
}

/// 抽象页面栅格化接口（纯 Dart）。
abstract class PageRaster {
  /// 将一页笔迹栅格化为 PNG。
  Future<PageRasterResult> rasterize(PageRasterRequest request);
}
