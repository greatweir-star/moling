/// 缺字/降级诊断的累积构造器（纯 Dart，可测）。
///
/// 引擎在逐字合成时自增 [totalCharacters]、[hanziDataHits]、
/// [outlineFallbacks] 或调用 [miss]，最后用 [build] 生成不可变的
/// [FallbackDiagnostics]。
class FallbackDiagnosticsBuilder {
  /// 已处理的「有效字符」数（不含空格与被跳过的 emoji）。
  int totalCharacters = 0;

  /// 命中笔顺数据中文字符数。
  int hanziDataHits = 0;

  /// 走 outline 兜底（西文 / 中文缺字）的字符数。
  int outlineFallbacks = 0;

  final Set<String> _missing = {};

  /// 记录一个缺失字符（自动去重）。
  void miss(String char) => _missing.add(char);

  /// 生成最终诊断。
  FallbackDiagnostics build() {
    final missing = _missing.toList();
    final summary = 'CJK hits $hanziDataHits, outline $outlineFallbacks, '
        'missing ${missing.length}';
    return FallbackDiagnostics(
      totalCharacters: totalCharacters,
      hanziDataHits: hanziDataHits,
      outlineFallbacks: outlineFallbacks,
      missingCharacters: missing,
      summary: summary,
    );
  }
}

/// 降级/显影等级。
enum DegradationLevel {
  /// 正常书写。
  normal,

  /// 显影降级（如缺字 fallback 比例过高时触发）。
  degraded,
}

/// 缺字 fallback 诊断。
class FallbackDiagnostics {
  /// 创建诊断。
  const FallbackDiagnostics({
    required this.totalCharacters,
    required this.hanziDataHits,
    required this.outlineFallbacks,
    required this.missingCharacters,
    required this.summary,
  });

  /// 总字符数。
  final int totalCharacters;

  /// 命中笔顺数据的中文字符数。
  final int hanziDataHits;

  /// 走 outline fallback 的字符数。
  final int outlineFallbacks;

  /// 缺失字符列表。
  final List<String> missingCharacters;

  /// 人可读摘要。
  final String summary;
}
