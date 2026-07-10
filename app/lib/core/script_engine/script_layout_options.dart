/// 手写速度档位。
enum SpeedProfile {
  /// 慢速。
  slow,

  /// 中速。
  normal,

  /// 快速。
  fast,
}

/// 精灵手写布局选项。
class ScriptLayoutOptions {
  /// 创建布局选项。
  const ScriptLayoutOptions({
    required this.maxWidth,
    required this.fontSize,
    required this.lineHeight,
    this.locale = 'zh-CN',
    this.deviceClass = 'phone',
    this.styleSeed = 0,
    this.speedProfile = SpeedProfile.normal,
  });

  /// 最大行宽。
  final double maxWidth;

  /// 目标字号。
  final double fontSize;

  /// 行高。
  final double lineHeight;

  /// 语言区域。
  final String locale;

  /// 设备类型（phone / tablet）。
  final String deviceClass;

  /// 手写扰动种子。
  final int styleSeed;

  /// 手写速度档位。
  final SpeedProfile speedProfile;
}
