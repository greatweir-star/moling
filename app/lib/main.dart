import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moling_app/presentation/moling_theme.dart';
import 'package:moling_app/presentation/paper_screen.dart';

void main() {
  runApp(
    const ProviderScope(
      child: MolingApp(),
    ),
  );
}

/// 墨灵应用根组件。
class MolingApp extends StatelessWidget {
  /// 创建应用根组件。
  const MolingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '墨灵',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        // 种子色取灵墨靛紫：Material 组件（菜单、水波纹等）
        // 与精灵灵墨同一色系，整体更「有灵」。
        colorScheme: ColorScheme.fromSeed(
          seedColor: MoLingTheme.spiritInk,
        ),
        fontFamily: 'LXGW',
      ),
      home: const PaperScreen(),
    );
  }
}
