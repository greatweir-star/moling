import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:moling_app/core/ink_engine/ink_engine.dart';
import 'package:moling_app/core/ink_engine/ink_sample.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/presentation/ink_painter.dart';

/// 书写输入层。
///
/// 仅负责把 Flutter 指针事件转换为 [InkSample] 并驱动 [InkEngine]，
/// 不创建 Oracle / Timer / MemoryRepository，也不重建整页。
///
/// 通过 [Listener] 监听指针事件，使用独立的重绘通知触发
/// [CustomPaint] 局部重绘，避免每次 move 调用 setState。
class InkLayer extends StatefulWidget {
  /// 创建书写输入层。
  ///
  /// [engine] 可选；若省略则在内部持有一个新的 [InkEngine]。
  /// [onStrokeEnded] 在一笔完成（被引擎接受）后回调，供上层 Controller
  /// 得知；本层内部不持有 Controller。
  /// [drinkProgress] 为饮墨进度（0 未饮，1 饮尽）；非零时按书写顺序
  /// 逆向回吸笔迹（见 [InkPainter.drinkProgress]）。
  const InkLayer({
    super.key,
    this.engine,
    this.onStrokeEnded,
    this.drinkProgress,
  });

  /// 注入的书写引擎（可空，省略时内部创建）。
  final InkEngine? engine;

  /// 一笔完成后的回调（引擎接受该笔时触发）。
  final void Function(Stroke)? onStrokeEnded;

  /// 饮墨进度通知（可空 = 永不饮墨）。
  final ValueNotifier<double>? drinkProgress;

  @override
  State<InkLayer> createState() => InkLayerState();
}

/// 独立重绘通知，封装 [ChangeNotifier] 以避免在外部调用受保护方法。
class _Repaint extends ChangeNotifier {
  /// 通知监听者需要重绘。
  void signal() => notifyListeners();
}

/// [InkLayer] 的状态，向外暴露笔画读取与快照/恢复能力。
class InkLayerState extends State<InkLayer> {
  late final InkEngine _engine;
  late final List<Stroke> _displayStrokes;
  final _Repaint _repaint = _Repaint();

  /// 稳定的实时采样点引用，传给 [InkPainter.current]。
  ///
  /// 指针事件处理中同步更新此列表，使 [InkPainter] 在重绘时能读取最新采样，
  /// 避免每次移动重新创建 [InkPainter] 实例（[InkEngine.currentRaw] 每次
  /// 返回新列表，无法在重绘时反映引擎最新状态）。
  final List<InkSample> _liveSamples = [];

  @override
  void initState() {
    super.initState();
    _engine = widget.engine ?? InkEngine();
    _displayStrokes = <Stroke>[];
  }

  @override
  void dispose() {
    _repaint.dispose();
    super.dispose();
  }

  /// 被本层持有的书写引擎。
  InkEngine get engine => _engine;

  /// 当前显示的全部已完成笔画（不可修改）。
  List<Stroke> get strokes => List.unmodifiable(_displayStrokes);

  /// 返回当前已完成笔画的深拷贝快照。
  List<Stroke> snapshot() => _displayStrokes
      .map((s) => Stroke(points: List<StrokePoint>.from(s.points)))
      .toList();

  /// 用快照覆盖当前显示（供上层取消饮墨时恢复）。
  void restore(List<Stroke> snapshot) {
    _displayStrokes
      ..clear()
      ..addAll(
        snapshot.map(
          (s) => Stroke(points: List<StrokePoint>.from(s.points)),
        ),
      );
    _repaint.signal();
  }

  /// 清空全部笔画与引擎状态。
  void clear() {
    _engine.clear();
    _displayStrokes.clear();
    _repaint.signal();
  }

  void _onPointerDown(PointerDownEvent event) {
    _engine.beginStroke(_toSample(event));
    _syncLiveSamples();
    _repaint.signal();
  }

  void _onPointerMove(PointerMoveEvent event) {
    _engine.addSample(_toSample(event));
    _syncLiveSamples();
    _repaint.signal();
  }

  void _onPointerUp(PointerUpEvent event) {
    _commitEnded();
    _liveSamples.clear();
    _repaint.signal();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _commitEnded();
    _liveSamples.clear();
    _repaint.signal();
  }

  /// 把引擎的当前原始采样同步到 [_liveSamples]。
  void _syncLiveSamples() {
    _liveSamples
      ..clear()
      ..addAll(_engine.currentRaw);
  }

  void _commitEnded() {
    final before = _engine.finished.length;
    _engine.endStroke();
    if (_engine.finished.length > before) {
      final stroke = _engine.finished.last;
      _displayStrokes.add(stroke);
      widget.onStrokeEnded?.call(stroke);
    }
  }

  InkSample _toSample(PointerEvent event) {
    final isStylus = event.kind == PointerDeviceKind.stylus;
    return InkSample(
      x: event.localPosition.dx,
      y: event.localPosition.dy,
      pressure: isStylus ? event.pressure.clamp(0.0, 1.0) : 1.0,
      timestampUs: event.timeStamp.inMicroseconds,
      tool: isStylus ? 'stylus' : 'finger',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: InkPainter(
            strokes: _displayStrokes,
            current: _liveSamples,
            repaint: widget.drinkProgress == null
                ? _repaint
                : Listenable.merge([_repaint, widget.drinkProgress]),
            drinkProgress: widget.drinkProgress,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}
