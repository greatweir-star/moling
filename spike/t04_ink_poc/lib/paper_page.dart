import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ink_painter.dart';
import 'stroke.dart';

/// 全屏手写页。
class PaperPage extends StatefulWidget {
  const PaperPage({super.key});

  @override
  State<PaperPage> createState() => _PaperPageState();
}

class _PaperPageState extends State<PaperPage> with SingleTickerProviderStateMixin {
  final List<Stroke> _finished = [];
  Stroke? _current;
  late AnimationController _fadeController;
  bool _dissolving = false;
  double _fade = 0;

  final List<double> _latencies = [];

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );
    _fadeController.addListener(() {
      setState(() {
        _fade = _fadeController.value;
      });
    });
  }

  @override
  void dispose() {
    _fadeController.dispose();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent event) {
    HapticFeedback.lightImpact();
    _current = Stroke(points: [StrokePoint(event.position, event.pressure, event.timeStamp)], kind: event.kind);
    _dissolving = false;
    _fade = 0;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_current == null) return;
    final latency = (DateTime.now().microsecondsSinceEpoch - event.timeStamp.inMicroseconds) / 1000;
    _latencies.add(latency);
    if (_latencies.length > 1000) _latencies.removeAt(0);
    setState(() {
      _current!.points.add(StrokePoint(event.position, event.pressure, event.timeStamp));
    });
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_current == null) return;
    setState(() {
      _finished.add(_current!);
      _current = null;
    });
  }

  void _triggerInkDrink() {
    setState(() {
      _dissolving = true;
    });
    _fadeController.forward(from: 0).then((_) {
      setState(() {
        _finished.clear();
        _dissolving = false;
        _fade = 0;
      });
      _fadeController.reset();
    });
  }

  void _clear() {
    setState(() {
      _finished.clear();
      _current = null;
      _fade = 0;
      _dissolving = false;
      _latencies.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF8F3),
      body: Listener(
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        child: CustomPaint(
          painter: InkPainter(
            finished: _finished,
            current: _current,
            dissolve: _dissolving,
            fade: _fade,
          ),
          size: Size.infinite,
        ),
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton(
            heroTag: 'drink',
            onPressed: _finished.isEmpty ? null : _triggerInkDrink,
            tooltip: '饮墨',
            child: const Icon(Icons.auto_fix_high),
          ),
          const SizedBox(height: 12),
          FloatingActionButton(
            heroTag: 'clear',
            onPressed: _clear,
            tooltip: '清屏',
            child: const Icon(Icons.clear),
          ),
        ],
      ),
    );
  }
}

