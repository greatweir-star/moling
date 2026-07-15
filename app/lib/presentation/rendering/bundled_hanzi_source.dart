/// 内置笔顺数据源：从打包资产一次性加载 3500 常用字 medians。
///
/// 资产 `assets/hanzi/medians-3500.json` 由 hanzi-writer-data（Arphic PL，
/// 许可证随包分发于 `assets/hanzi/ARPHICPL.TXT`）在构建期子集化生成，
/// 坐标已预翻转为 [HanziGlyphSource] 约定的「原点左上、y 向下」1024 网格。
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:moling_app/core/script_engine/script_engine.dart';

/// 打包资产笔顺数据源（整表一次加载、内存缓存）。
class BundledHanziGlyphSource implements HanziGlyphSource {
  /// 创建数据源。[assetPath] 可注入以便测试。
  BundledHanziGlyphSource({
    this.assetPath = 'assets/hanzi/medians-3500.json',
  });

  /// medians 资产路径。
  final String assetPath;

  Future<Map<String, dynamic>>? _table;

  Future<Map<String, dynamic>> _load() => _table ??= rootBundle
      .loadString(assetPath)
      .then((s) => jsonDecode(s) as Map<String, dynamic>);

  @override
  Future<List<List<List<double>>>?> mediansFor(String char) async {
    final table = await _load();
    final raw = table[char];
    if (raw is! List) return null;
    return raw
        .map(
          (stroke) => (stroke as List)
              .map(
                (p) => (p as List)
                    .map((v) => (v as num).toDouble())
                    .toList(growable: false),
              )
              .toList(growable: false),
        )
        .toList(growable: false);
  }
}
