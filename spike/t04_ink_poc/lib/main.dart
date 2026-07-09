import 'package:flutter/material.dart';
import 'paper_page.dart';

void main() {
  runApp(const InkApp());
}

class InkApp extends StatelessWidget {
  const InkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MoLing Ink PoC',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.brown),
      ),
      home: const PaperPage(),
    );
  }
}
