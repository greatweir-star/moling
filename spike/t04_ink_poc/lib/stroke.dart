import 'dart:ui';

class Stroke {
  final List<StrokePoint> points;
  final PointerDeviceKind kind;
  Stroke({required this.points, required this.kind});
}

class StrokePoint {
  final Offset position;
  final double pressure;
  final Duration timestamp;
  StrokePoint(this.position, this.pressure, this.timestamp);
}
