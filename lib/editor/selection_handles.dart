import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'selection_operations.dart';

/// The transform controls are sized in viewport units, independently of zoom.
class SelectionHandles extends StatelessWidget {
  const SelectionHandles({
    super.key,
    required this.frame,
    required this.onDown,
    required this.onMove,
    required this.onUp,
    required this.onCancel,
  });

  final SelectionFrame frame;
  final void Function(int index, PointerDownEvent event) onDown;
  final ValueChanged<PointerMoveEvent> onMove;
  final ValueChanged<PointerUpEvent> onUp;
  final ValueChanged<PointerCancelEvent> onCancel;

  static const _hitRadius = 20.0;
  static const _minimumFrameSize = 44.0;
  static const _cornerTargetOffset = 12.0;
  static const _rotationDistance = 28.0;
  static const _labels = [
    'Cambiar tamaño, esquina superior izquierda',
    'Cambiar tamaño, esquina superior derecha',
    'Cambiar tamaño, esquina inferior derecha',
    'Cambiar tamaño, esquina inferior izquierda',
    'Girar selección',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = colors.brightness == Brightness.dark
        ? colors.onPrimary
        : colors.primary;
    // Leave a gap between corner targets for moving even a very small selection.
    final displayFrame = SelectionFrame(
      center: frame.center,
      size: Size(
        math.max(frame.size.width, _minimumFrameSize),
        math.max(frame.size.height, _minimumFrameSize),
      ),
      rotation: frame.rotation,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final top = displayFrame.topCenter;
        final direction = Offset(
          math.sin(displayFrame.rotation),
          -math.cos(displayFrame.rotation),
        );
        final above = top + direction * _rotationDistance;
        final below = displayFrame.center * 2 - above;
        final viewport = constraints.biggest;
        final visibleAbove = _visiblePoint(above, viewport);
        final visibleBelow = _visiblePoint(below, viewport);
        final flipped =
            (visibleAbove - above).distanceSquared >
            (visibleBelow - below).distanceSquared;
        final stem = flipped ? displayFrame.center * 2 - top : top;
        final points = [
          ...displayFrame.corners,
          if (flipped) visibleBelow else visibleAbove,
        ];
        final targets = [
          for (final corner in points.take(4))
            Rect.fromCircle(
              center: _cornerTargetCenter(corner),
              radius: _hitRadius,
            ),
          Rect.fromCircle(center: points.last, radius: _hitRadius),
        ];

        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: CustomPaint(
                painter: _FramePainter(displayFrame, points.last, stem, ink),
              ),
            ),
            for (var index = 0; index < points.length; index++)
              _handle(index, points, targets, ink),
          ],
        );
      },
    );
  }

  Offset _visiblePoint(Offset point, Size viewport) {
    final horizontal = math.min(_hitRadius, viewport.width / 2);
    final vertical = math.min(_hitRadius, viewport.height / 2);
    return Offset(
      point.dx.clamp(horizontal, viewport.width - horizontal),
      point.dy.clamp(vertical, viewport.height - vertical),
    );
  }

  Offset _cornerTargetCenter(Offset corner) {
    final outward = corner - frame.center;
    return corner + outward * (_cornerTargetOffset / outward.distance);
  }

  Widget _handle(
    int index,
    List<Offset> points,
    List<Rect> targets,
    Color ink,
  ) {
    final point = points[index];
    final rotation = index == 4;
    final target = targets[index];
    final knobSize = rotation ? 18.0 : 10.0;
    return Positioned.fromRect(
      rect: target,
      child: MouseRegion(
        cursor: rotation ? SystemMouseCursors.grab : _resizeCursor(point),
        child: Semantics(
          label: _labels[index],
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              // A small selection can have overlapping targets. Use the closest
              // visible control inside the pointer's hit area.
              final press = target.topLeft + event.localPosition;
              onDown(_nearestHandle(press, points, targets, index), event);
            },
            onPointerMove: onMove,
            onPointerUp: onUp,
            onPointerCancel: onCancel,
            child: Stack(
              children: [
                Positioned.fromRect(
                  rect: Rect.fromCenter(
                    center: point - target.topLeft,
                    width: knobSize,
                    height: knobSize,
                  ),
                  child: Transform.rotate(
                    key: ValueKey('selection-handle-$index'),
                    angle: rotation ? 0 : frame.rotation,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: rotation ? BoxShape.circle : BoxShape.rectangle,
                        border: Border.all(color: ink, width: 1.5),
                      ),
                      child: rotation
                          ? Icon(Icons.rotate_right, color: ink, size: 12)
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int _nearestHandle(
    Offset press,
    List<Offset> points,
    List<Rect> targets,
    int best,
  ) {
    var distance = (points[best] - press).distanceSquared;
    for (var index = 0; index < points.length; index++) {
      final delta = points[index] - press;
      if (targets[index].contains(press) && delta.distanceSquared < distance) {
        distance = delta.distanceSquared;
        best = index;
      }
    }
    return best;
  }

  MouseCursor _resizeCursor(Offset point) {
    final delta = point - frame.center;
    final direction = (math.atan2(delta.dy, delta.dx) / (math.pi / 4)).round();
    return switch (direction % 4) {
      0 => SystemMouseCursors.resizeLeftRight,
      1 => SystemMouseCursors.resizeUpLeftDownRight,
      2 => SystemMouseCursors.resizeUpDown,
      _ => SystemMouseCursors.resizeUpRightDownLeft,
    };
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.frame, this.rotationHandle, this.stem, this.ink);

  final SelectionFrame frame;
  final Offset rotationHandle;
  final Offset stem;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addPolygon(frame.corners, true)
      ..moveTo(stem.dx, stem.dy)
      ..lineTo(rotationHandle.dx, rotationHandle.dy);
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawPath(path, paint);
    paint
      ..color = ink
      ..strokeWidth = 1.4;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.frame.center != frame.center ||
      old.frame.size != frame.size ||
      old.frame.rotation != frame.rotation ||
      old.rotationHandle != rotationHandle ||
      old.stem != stem ||
      old.ink != ink;
}
