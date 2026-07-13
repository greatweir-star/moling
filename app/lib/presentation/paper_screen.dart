/// 纸张主画布与六层整合。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moling_app/core/models/session_state.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/di.dart';
import 'package:moling_app/presentation/ink_layer.dart';
import 'package:moling_app/presentation/reply_layer.dart';
import 'package:moling_app/presentation/session_controller.dart';

/// 墨灵主画布：等待记忆仓库就绪后组装六层 [Stack] 的会话页面。
class PaperScreen extends ConsumerStatefulWidget {
  /// 创建纸张页。
  const PaperScreen({super.key});

  @override
  ConsumerState<PaperScreen> createState() => _PaperScreenState();
}

class _PaperScreenState extends ConsumerState<PaperScreen> {
  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(memoryRepoProvider);
    return repo.when(
      data: (memory) => _PaperCanvas(memory: memory),
      loading: () => const _PaperPlaceholder(),
      error: (_, __) => const _PaperPlaceholder(),
    );
  }
}

class _PaperCanvas extends ConsumerStatefulWidget {
  const _PaperCanvas({required this.memory});

  final MemoryRepository memory;

  @override
  ConsumerState<_PaperCanvas> createState() => _PaperCanvasState();
}

class _PaperCanvasState extends ConsumerState<_PaperCanvas>
    with SingleTickerProviderStateMixin {
  late final PaperSessionController _controller;
  final GlobalKey<InkLayerState> _inkKey = GlobalKey<InkLayerState>();
  final ValueNotifier<double> _progress = ValueNotifier<double>(0);
  final ValueNotifier<double> _opacity = ValueNotifier<double>(1);
  final ValueNotifier<SessionState> _state =
      ValueNotifier<SessionState>(SessionState.listening);
  late final AnimationController _breath;

  @override
  void initState() {
    super.initState();
    _controller = PaperSessionController(
      inkHandle: _InkLayerHandle(_inkKey),
      pageRaster: ref.read(pageRasterProvider),
      glyphRasterizer: ref.read(glyphRasterizerProvider),
      scriptEngine: ref.read(scriptEngineProvider),
      oracleClient: ref.read(oracleClientProvider),
      memoryRepository: widget.memory,
    );
    _controller.addListener(_onControllerChanged);
    _controller.onReplyProgress = (p) => _progress.value = p;
    _controller.onReplyOpacity = (o) => _opacity.value = o;
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  void _onControllerChanged() {
    _state.value = _controller.state;
  }

  @override
  void dispose() {
    _breath.dispose();
    _controller.dispose();
    _progress.dispose();
    _opacity.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _controller.handlePenDown(),
      onPointerUp: (_) => _controller.handlePenUp(),
      child: Scaffold(
        backgroundColor: const Color(0xFFD8C49A),
        body: Stack(
          children: [
            const _PaperBackground(),
            ListenableBuilder(
              listenable: _state,
              builder: (context, _) => AnimatedOpacity(
                duration: const Duration(milliseconds: 1100),
                opacity: _controller.state == SessionState.drinking ? 0 : 1,
                onEnd: () {
                  if (_controller.state == SessionState.drinking) {
                    _controller.onDrinkStageDone();
                  }
                },
                child: InkLayer(key: _inkKey),
              ),
            ),
            ListenableBuilder(
              listenable: _state,
              builder: (context, _) => _BreathLayer(
                visible: _controller.state == SessionState.thinking,
                breath: _breath,
              ),
            ),
            IgnorePointer(
              child: CustomPaint(
                painter: ReplyLayer(
                  strokes: _controller.replyStrokes,
                  progress: _progress,
                  opacity: _opacity,
                  origin: const ui.Offset(28, 110),
                ),
                size: Size.infinite,
              ),
            ),
            ListenableBuilder(
              listenable: _state,
              builder: (context, _) {
                final page = _controller.memoryPage;
                if (page == null) return const SizedBox.shrink();
                return IgnorePointer(
                  child: CustomPaint(
                    painter: _MemoryPainter(page.strokes),
                    size: Size.infinite,
                  ),
                );
              },
            ),
            ListenableBuilder(
              listenable: _state,
              builder: (context, _) {
                if (!_controller.helpVisible) {
                  return const SizedBox.shrink();
                }
                return GestureDetector(
                  onTap: () => _controller.handleHelpTap(),
                  child: const _HelpCard(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _InkLayerHandle implements InkLayerHandle {
  _InkLayerHandle(this.key);

  final GlobalKey<InkLayerState> key;

  @override
  List<Stroke> get strokes => key.currentState?.strokes ?? const [];

  @override
  List<Stroke> snapshot() => key.currentState?.snapshot() ?? const [];

  @override
  void restore(List<Stroke> snapshot) => key.currentState?.restore(snapshot);

  @override
  void clear() => key.currentState?.clear();
}

class _PaperPlaceholder extends StatelessWidget {
  const _PaperPlaceholder();

  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: Color(0xFFD8C49A),
        child: SizedBox.expand(),
      );
}

class _PaperBackground extends StatelessWidget {
  const _PaperBackground();

  @override
  Widget build(BuildContext context) => const CustomPaint(
        painter: _PaperTexturePainter(),
        size: Size.infinite,
      );
}

class _PaperTexturePainter extends CustomPainter {
  const _PaperTexturePainter();

  /// 用固定种子保证纹理稳定不随帧变化。
  static const int _seed = 1701;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final random = math.Random(_seed);

    // 1) 纤维纹理：水平方向
    final fiberPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (double y = 0; y < size.height; y += 3.0) {
      if (random.nextDouble() < 0.55) continue;
      fiberPaint.strokeWidth = 0.15 + random.nextDouble() * 0.35;
      fiberPaint.color = Color.fromARGB(
        (random.nextDouble() * 25).round() + 5,
        0xA0, 0x88, 0x60,
      );
      final xOff = (random.nextDouble() - 0.5) * 4;
      canvas.drawLine(
        Offset(xOff, y),
        Offset(size.width + xOff, y),
        fiberPaint,
      );
    }

    // 2) 纤维纹理：垂直方向（稀疏一些）
    for (double x = 0; x < size.width; x += 4.0) {
      if (random.nextDouble() < 0.65) continue;
      fiberPaint.strokeWidth = 0.1 + random.nextDouble() * 0.25;
      fiberPaint.color = Color.fromARGB(
        (random.nextDouble() * 20).round() + 3,
        0xA0, 0x88, 0x60,
      );
      final yOff = (random.nextDouble() - 0.5) * 4;
      canvas.drawLine(
        Offset(x, yOff),
        Offset(x, size.height + yOff),
        fiberPaint,
      );
    }

    // 3) 边缘旧化晕染（vignette）
    final rect = Offset.zero & size;
    final vignetteShader = ui.Gradient.radial(
      rect.center,
      size.shortestSide * 0.50,
      const [Color(0x00000000), Color(0x20806040), Color(0x60806040)],
      const [0.50, 0.80, 1.0],
    );
    canvas.drawRect(rect, Paint()..shader = vignetteShader);

    // 4) 不规则旧化斑点
    for (var i = 0; i < 80; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final r = 2.0 + random.nextDouble() * 10.0;
      final alpha = (random.nextDouble() * 25).round() + 5;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..color = Color.fromARGB(alpha, 0x80, 0x60, 0x40),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _BreathLayer extends StatelessWidget {
  const _BreathLayer({
    required this.visible,
    required this.breath,
  });

  final bool visible;
  final Animation<double> breath;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 400),
          opacity: visible ? 1 : 0,
          child: FadeTransition(
            opacity: breath,
            child: const Center(child: _BreathDot()),
          ),
        ),
      );
}

class _BreathDot extends StatelessWidget {
  const _BreathDot();

  @override
  Widget build(BuildContext context) => Container(
        width: 12,
        height: 12,
        decoration: const BoxDecoration(
          color: Color(0x334A5A7B),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x224A5A7B),
              blurRadius: 18,
              spreadRadius: 6,
            ),
          ],
        ),
      );
}

class _MemoryPainter extends CustomPainter {
  const _MemoryPainter(this.strokes);

  final List<Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x3399A0B0)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final stroke in strokes) {
      final pts = stroke.points;
      if (pts.length < 2) continue;
      paint.strokeWidth = (pts.first.width + pts.last.width) / 2;
      for (var i = 0; i < pts.length - 1; i++) {
        canvas.drawLine(
          Offset(pts[i].x, pts[i].y),
          Offset(pts[i + 1].x, pts[i + 1].y),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MemoryPainter old) => strokes != old.strokes;
}

class _HelpCard extends StatelessWidget {
  const _HelpCard();

  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: Color(0xCCD8C49A),
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              '抬笔静候片刻，墨灵会把你的字饮下，再写下回应。',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF5A5040), fontSize: 16),
            ),
          ),
        ),
      );
}
