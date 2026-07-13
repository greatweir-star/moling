import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.brown),
        fontFamily: 'MoLingCursive',
      ),
      home: const PaperScreen(),
    );
  }
}
