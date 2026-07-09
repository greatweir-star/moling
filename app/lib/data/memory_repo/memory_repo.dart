/// 本地记忆仓库。
library;

import 'package:moling_app/core/models/stroke.dart';

/// 一页记忆。
class MemoryPage {
  /// 创建页。
  const MemoryPage({
    required this.id,
    required this.createdAt,
    required this.strokes,
  });

  /// 唯一标识。
  final String id;

  /// 创建时间。
  final DateTime createdAt;

  /// 用户笔迹。
  final List<Stroke> strokes;
}

/// 本地记忆仓库。
class MemoryRepository {
  final List<MemoryPage> _pages = [];

  /// 所有记忆页。
  List<MemoryPage> get pages => List.unmodifiable(_pages);

  /// 写入一页。
  Future<void> write(MemoryPage page) async {
    _pages.add(page);
  }

  /// 按关键词召回（V1 先简单匹配）。
  Future<List<MemoryPage>> recall(String hint) async => _pages
      .where(
        (p) => p.id.toLowerCase().contains(hint.toLowerCase()),
      )
      .toList();
}
