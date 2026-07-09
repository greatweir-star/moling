import 'package:flutter/material.dart';

/// 空白纸张页，作为墨灵主画布。
class PaperScreen extends StatelessWidget {
  /// 创建纸张页。
  const PaperScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF8F3),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          color: Color(0xFFFAF8F3),
        ),
        child: CustomPaint(
          painter: _PaperTexturePainter(),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _PaperTexturePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFEAE6DC)
      ..strokeWidth = 0.5;
    const spacing = 40.0;
    for (var y = spacing; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
