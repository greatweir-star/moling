/// 墨灵统一视觉令牌：「烛光书房 · 纸间有灵」。
///
/// 设计基调：做旧羊皮纸上的一次夜写——用户墨迹是温润的松烟墨，
/// 精灵回应是带微光的「灵墨」（靛紫辉光），环境是烛光晕影下的
/// 夜靛与烛金。全部界面颜色从这里取值，不在各层散落硬编码。
library;

import 'dart:ui';

/// 墨灵调色板与视觉常量。
abstract final class MoLingTheme {
  // —— 纸与环境 ——

  /// 羊皮纸底色（占位页/加载页，与 background_b.png 同调）。
  static const Color parchment = Color(0xFFD8C49A);

  /// 烛光晕影边缘色（纸张四周的暗角，营造烛光照明感）。
  static const Color vignetteEdge = Color(0x2E1A1008);

  // —— 墨 ——

  /// 用户墨迹：松烟墨（近黑，带一丝暖褐，不用纯黑）。
  static const Color userInk = Color(0xFF241F1A);

  /// 精灵灵墨主色：夜写靛紫，比用户墨明显「另一个存在」。
  static const Color spiritInk = Color(0xFF433A6E);

  /// 灵墨辉光色：灵墨外圈的微光（配合 blur 使用）。
  static const Color spiritGlow = Color(0xFF8F7FE8);

  /// 记忆浮现墨色：褪色的旧灵墨（半透明灰紫）。
  static const Color memoryInk = Color(0x40766E9E);

  // —— 夜靛与烛金（引导/菜单等 UI 面）——

  /// 夜靛底（引导遮罩背景）。
  static const Color nightIndigo = Color(0xE61A1528);

  /// 烛金（标题、强调）。
  static const Color candleGold = Color(0xFFD9A85C);

  /// 烛金淡（副文案）。
  static const Color candleGoldDim = Color(0xFFB99A6B);

  /// 羊皮纸浅面（卡片/菜单背景）。
  static const Color paperFace = Color(0xFFF5E6D0);

  /// 纸面正文墨色（卡片文字）。
  static const Color paperText = Color(0xFF3A3024);

  /// 纸面次要墨色。
  static const Color paperTextDim = Color(0xFF6B5B45);

  /// 引导按钮底色：夜写靛紫的深面。
  static const Color guideButton = Color(0xFF4A3E72);

  // —— 沉思呼吸光点 ——

  /// 沉思光点核心色。
  static const Color breathCore = Color(0x558F7FE8);

  /// 沉思光点外晕色。
  static const Color breathHalo = Color(0x338F7FE8);
}
