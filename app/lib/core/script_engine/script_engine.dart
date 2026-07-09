/// 精灵手写合成引擎。
library;

// 使用抽象接口是为了在 ADR 后支持双通道实现（笔顺数据 + 字体细化），
// 因此本文件允许单方法抽象接口。
// ignore_for_file: one_member_abstracts

import 'package:moling_app/core/models/spirit_stroke.dart';

/// 合成引擎接口。
abstract class ScriptEngine {
  /// 将句子合成为精灵笔迹。
  Future<List<SpiritStroke>> synthesize(String sentence);
}

/// 占位实现，等 M0 ADR 后接入真实双通道管线。
class StubScriptEngine implements ScriptEngine {
  /// 创建占位引擎。
  const StubScriptEngine();

  @override
  Future<List<SpiritStroke>> synthesize(String sentence) async => const [
        SpiritStroke(
          points: [SpiritPoint(0, 0), SpiritPoint(10, 0)],
        ),
      ];
}
