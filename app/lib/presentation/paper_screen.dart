/// 纸张主画布与六层整合。
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moling_app/core/models/session_state.dart';
import 'package:moling_app/core/models/spirit_stroke.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/di.dart';
import 'package:moling_app/presentation/ink_layer.dart';
import 'package:moling_app/presentation/moling_theme.dart';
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
    with TickerProviderStateMixin {
  late final PaperSessionController _controller;
  final GlobalKey<InkLayerState> _inkKey = GlobalKey<InkLayerState>();
  final ValueNotifier<double> _progress = ValueNotifier<double>(0);
  final ValueNotifier<double> _opacity = ValueNotifier<double>(1);

  /// 饮墨进度（0 未饮 → 1 饮尽）：驱动 InkPainter 的逐笔回吸动画。
  final ValueNotifier<double> _drinkProgress = ValueNotifier<double>(0);
  final ValueNotifier<SessionState> _state =
      ValueNotifier<SessionState>(SessionState.listening);
  late final AnimationController _breath;
  late final AnimationController _drinkAnim;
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
    // 饮墨回吸动画：1000ms 内笔迹按书写顺序倒放被纸吸回，
    // easeIn 让起始徐缓、尾段加速，像墨被越吸越快。
    _drinkAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _drinkAnim.addListener(() {
      _drinkProgress.value =
          Curves.easeIn.transform(_drinkAnim.value);
    });
  }

  void _onControllerChanged() {
    final previous = _state.value;
    _state.value = _controller.state;
    // 进入饮墨态：纸面开始"喝墨"——笔迹逐笔倒放回吸（drinkProgress
    // 0→1），1100ms 后触发 onDrinkStageDone 过渡到 thinking 态。
    if (_controller.state == SessionState.drinking &&
        previous != SessionState.drinking) {
      _drinkAnim.forward(from: 0);
      _drinkTimer?.cancel();
      _drinkTimer = Timer(const Duration(milliseconds: 1100), () {
        _controller.onDrinkStageDone();
      });
    }
    // 退出饮墨态时取消待发 Timer 与回吸动画。
    if (previous == SessionState.drinking &&
        _controller.state != SessionState.drinking) {
      _drinkTimer?.cancel();
      _drinkTimer = null;
      // 饮墨完成时控制器已通过 InkLayerHandle 清空被喝下的笔迹；
      // 取消饮墨时控制器已恢复快照。此处复位回吸进度，
      // 让新写的字（或恢复的笔迹）立即完整可见。
      _drinkAnim.stop();
      _drinkAnim.value = 0;
      _drinkProgress.value = 0;
    }
  }

  @override
  void dispose() {
    _drinkTimer?.cancel();
    _breath.dispose();
    _drinkAnim.dispose();
    _controller.dispose();
    _progress.dispose();
    _opacity.dispose();
    _drinkProgress.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        if (_showGuide) return;
        // 记忆页浮现时，任意触碰即合上旧页回到当前页（否则只能等
        // 120s 超时，测试版反馈为"卡住"）。
        if (_controller.state == SessionState.memoryShown) {
          _controller.onMemoryDismissed();
          return;
        }
        _controller.handlePenDown();
      },
      onPointerUp: (_) {
        if (_showGuide) return;
        if (_controller.state == SessionState.memoryShown) return;
        _controller.handlePenUp();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            const _PaperBackground(),
            // 烛光晕影：纸张四角轻微压暗，营造烛光下夜写的氛围。
            const _VignetteLayer(),
            // 手写笔迹层：饮墨时笔迹按书写顺序被纸逐笔"吸"回
            // （drinkProgress 驱动 InkPainter 倒放回吸），取消饮墨立即
            // 复原；饮墨完成后清空，回应写在干净纸面上。
            InkLayer(key: _inkKey, drinkProgress: _drinkProgress),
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
                    painter: _MemoryPainter(page.strokes, page.spirit),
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
                onDivine: () => _controller.requestDivination(),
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
        color: MoLingTheme.parchment,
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

/// 烛光晕影层：中心透明、四周轻微压暗的径向渐变，
/// 让纸面像被一盏烛灯照着，不遮挡书写。
class _VignetteLayer extends StatelessWidget {
  const _VignetteLayer();

  @override
  Widget build(BuildContext context) => const IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 1.15,
              colors: [
                Color(0x00000000),
                Color(0x00000000),
                MoLingTheme.vignetteEdge,
              ],
              stops: [0, 0.62, 1],
            ),
          ),
          child: SizedBox.expand(),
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
          color: MoLingTheme.nightIndigo,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 标题带一层灵墨辉光，与精灵回应的灵墨呼应。
                  const Text(
                    '墨灵',
                    style: TextStyle(
                      color: MoLingTheme.candleGold,
                      fontSize: 46,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 10,
                      shadows: [
                        Shadow(
                          color: MoLingTheme.spiritGlow,
                          blurRadius: 24,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '点击开始书写，然后在纸上落笔',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: MoLingTheme.candleGoldDim,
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
                        backgroundColor: MoLingTheme.guideButton,
                        foregroundColor: MoLingTheme.paperFace,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(26),
                          side: const BorderSide(
                            color: MoLingTheme.candleGoldDim,
                          ),
                        ),
                        elevation: 6,
                        shadowColor: MoLingTheme.spiritGlow,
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
                      color: MoLingTheme.candleGoldDim.withValues(alpha: 0.7),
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
  const _MenuButton({
    required this.onClear,
    required this.onHelp,
    required this.onDivine,
  });

  final VoidCallback onClear;
  final VoidCallback onHelp;

  /// 墨占求签入口。
  final VoidCallback onDivine;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        icon: const Icon(
          Icons.auto_awesome,
          color: MoLingTheme.paperTextDim,
          size: 24,
        ),
        color: MoLingTheme.paperFace,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: MoLingTheme.candleGoldDim.withValues(alpha: 0.5),
          ),
        ),
        elevation: 4,
        onSelected: (value) {
          switch (value) {
            case 'divine':
              onDivine();
            case 'clear':
              onClear();
            case 'help':
              onHelp();
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: 'divine',
            child: ListTile(
              leading: Icon(
                Icons.brightness_3_outlined,
                color: MoLingTheme.paperTextDim,
              ),
              title: Text(
                '求一签',
                style: TextStyle(color: MoLingTheme.paperText),
              ),
              subtitle: Text(
                '写下所问后停笔，墨灵以你的笔迹起卦',
                style: TextStyle(
                  color: MoLingTheme.paperTextDim,
                  fontSize: 11,
                ),
              ),
              dense: true,
            ),
          ),
          const PopupMenuItem(
            value: 'clear',
            child: ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: MoLingTheme.paperTextDim,
              ),
              title: Text(
                '清空本页',
                style: TextStyle(color: MoLingTheme.paperText),
              ),
              dense: true,
            ),
          ),
          const PopupMenuItem(
            value: 'help',
            child: ListTile(
              leading: Icon(
                Icons.info_outline,
                color: MoLingTheme.paperTextDim,
              ),
              title: Text(
                '显示操作说明',
                style: TextStyle(color: MoLingTheme.paperText),
              ),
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
        width: 14,
        height: 14,
        decoration: const BoxDecoration(
          color: MoLingTheme.breathCore,
          shape: BoxShape.circle,
          boxShadow: [
            // 内晕：灵墨微光。
            BoxShadow(
              color: MoLingTheme.breathHalo,
              blurRadius: 20,
              spreadRadius: 8,
            ),
            // 外晕：更大更淡，像灵在纸下呼吸。
            BoxShadow(
              color: MoLingTheme.breathHalo,
              blurRadius: 44,
              spreadRadius: 20,
            ),
          ],
        ),
      );
}

class _MemoryPainter extends CustomPainter {
  const _MemoryPainter(this.strokes, this.spirit);

  final List<Stroke> strokes;

  /// 该页归档的灵墨回应（与 ReplyLayer 相同的排版原点平移）。
  final List<SpiritStroke>? spirit;

  /// 灵墨回应在页面上的排版原点（与 ReplyLayer.origin 一致）。
  static const ui.Offset _spiritOrigin = ui.Offset(28, 110);

  @override
  void paint(Canvas canvas, Size size) {
    // 旧页用户字迹：褪色的墨。
    final paint = Paint()
      ..color = MoLingTheme.memoryInk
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
    // 旧页灵墨回应：褪色的靛紫，与当时书写位置一致。
    final replies = spirit;
    if (replies == null || replies.isEmpty) return;
    canvas.save();
    canvas.translate(_spiritOrigin.dx, _spiritOrigin.dy);
    final spiritPaint = Paint()
      ..color = MoLingTheme.spiritInk.withValues(alpha: 0.38)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final s in replies) {
      final pts = s.points;
      spiritPaint.strokeWidth = s.width;
      if (pts.length == 1) {
        canvas.drawCircle(
          Offset(pts.first.x, pts.first.y),
          s.width / 2,
          spiritPaint,
        );
        continue;
      }
      for (var i = 0; i < pts.length - 1; i++) {
        canvas.drawLine(
          Offset(pts[i].x, pts[i].y),
          Offset(pts[i + 1].x, pts[i + 1].y),
          spiritPaint,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MemoryPainter old) =>
      strokes != old.strokes || spirit != old.spirit;
}

class _HelpCard extends StatelessWidget {
  const _HelpCard();

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: MoLingTheme.parchment.withValues(alpha: 0.8),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 32),
            padding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 24,
            ),
            decoration: BoxDecoration(
              color: MoLingTheme.paperFace,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: MoLingTheme.candleGoldDim.withValues(alpha: 0.6),
              ),
              boxShadow: const [
                BoxShadow(
                  color: MoLingTheme.breathHalo,
                  blurRadius: 32,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: const Text(
              '抬笔静候片刻，墨灵会把你的字饮下，再写下回应。',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: MoLingTheme.paperText,
                fontSize: 16,
                height: 1.6,
              ),
            ),
          ),
        ),
      );
}
