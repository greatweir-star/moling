/// 纸张主画布与六层整合。
library;

import 'dart:async';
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
  bool _showGuide = true;

  Timer? _drinkTimer;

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
    final previous = _state.value;
    _state.value = _controller.state;
    // 进入饮墨态时：保持 InkLayer 始终可见（不随 opacity 渐隐），
    // 用 Timer 延迟触发 onDrinkStageDone 过渡到 thinking 态。
    if (_controller.state == SessionState.drinking &&
        previous != SessionState.drinking) {
      _drinkTimer?.cancel();
      _drinkTimer = Timer(const Duration(milliseconds: 1100), () {
        _controller.onDrinkStageDone();
      });
    }
    // 退出饮墨态（用户落笔取消、超时等）时取消待发 Timer。
    if (previous == SessionState.drinking &&
        _controller.state != SessionState.drinking) {
      _drinkTimer?.cancel();
      _drinkTimer = null;
    }
  }

  @override
  void dispose() {
    _drinkTimer?.cancel();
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
      onPointerDown: (_) {
        if (!_showGuide) _controller.handlePenDown();
      },
      onPointerUp: (_) {
        if (!_showGuide) _controller.handlePenUp();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            const _PaperBackground(),
            // 手写笔迹层：始终保持可见，饮墨时不渐隐。
            // 饮墨 → thinking 的过渡由 _drinkTimer 在 _onControllerChanged 中触发。
            InkLayer(key: _inkKey),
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
            if (_showGuide)
              _GuideOverlay(onStart: () => setState(() => _showGuide = false)),
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              right: 8,
              child: _MenuButton(
                onClear: () {
                  _inkKey.currentState?.clear();
                },
                onHelp: () => _controller.handleHelpTap(),
              ),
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
  Widget build(BuildContext context) => const SizedBox.expand(
        child: Image(
          image: AssetImage('assets/background_b.png'),
          fit: BoxFit.cover,
        ),
      );
}

class _GuideOverlay extends StatelessWidget {
  const _GuideOverlay({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: false,
        child: ColoredBox(
          color: const Color(0xCC2C2418),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '墨灵',
                    style: TextStyle(
                      color: Color(0xFFF5E6D0),
                      fontSize: 42,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 8,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '点击开始书写，然后在纸上落笔',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFD4C4A8),
                      fontSize: 18,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 40),
                  SizedBox(
                    width: 180,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: onStart,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF8B7355),
                        foregroundColor: const Color(0xFFF5E6D0),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(26),
                        ),
                        elevation: 4,
                      ),
                      child: const Text(
                        '开始书写',
                        style: TextStyle(fontSize: 18, letterSpacing: 4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Text(
                    '用手指在屏幕上书写，墨灵会感应你的笔迹',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: const Color(0xFFB0A088).withValues(alpha: 0.7),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.onClear, required this.onHelp});

  final VoidCallback onClear;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        icon: const Icon(
          Icons.menu_rounded,
          color: Color(0xFF3A3024),
          size: 28,
        ),
        color: const Color(0xFFF5E6D0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 4,
        onSelected: (value) {
          switch (value) {
            case 'clear':
              onClear();
            case 'help':
              onHelp();
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: 'clear',
            child: ListTile(
              leading: Icon(Icons.delete_outline, color: Color(0xFF6B5B45)),
              title: Text('清空本页',
                  style: TextStyle(color: Color(0xFF3A3024))),
              dense: true,
            ),
          ),
          const PopupMenuItem(
            value: 'help',
            child: ListTile(
              leading: Icon(Icons.info_outline, color: Color(0xFF6B5B45)),
              title: Text('显示操作说明',
                  style: TextStyle(color: Color(0xFF3A3024))),
              dense: true,
            ),
          ),
        ],
      );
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
