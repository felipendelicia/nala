import 'dart:math' as math;
import 'dart:ui';

import 'package:apuntes/document/notebook.dart';
import 'package:apuntes/document/page_object.dart';
import 'package:apuntes/editor/selection_operations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final object = PageObject(
    id: 'object',
    kind: PageObjectKind.text,
    text: 'Nota',
    x: 100,
    y: 120,
    width: 80,
    height: 40,
    rotation: math.pi / 2,
  );
  final locked = object.copyWith(id: 'locked', x: 300, locked: true);
  final stroke = InkStroke(
    id: 'ink',
    tool: InkTool.pen,
    argb: 0xff202020,
    width: 4,
    pressureCurve: PressureCurve.uniform,
    points: [
      InkPoint(x: 10, y: 20, pressure: .25),
      InkPoint(x: 30, y: 40, pressure: .5),
    ],
    audioRecordingId: 'audio',
    audioOffsetMs: 125,
  );
  final page = NotebookPage(
    id: 'page',
    width: 500,
    height: 700,
    background: const PageBackground.paper(PaperPattern.blank),
    objects: [object, locked],
    strokes: [stroke],
  );

  test('a single editable object retains its oriented corners', () {
    final frame = SelectionFrame.of(page, {'object', 'locked'})!;
    expect(frame.center, const Offset(140, 140));
    expect(frame.size, const Size(80, 40));
    expect(frame.rotation, math.pi / 2);
    expect(frame.corners, [
      offsetMoreOrLessEquals(const Offset(160, 100)),
      offsetMoreOrLessEquals(const Offset(160, 180)),
      offsetMoreOrLessEquals(const Offset(120, 180)),
      offsetMoreOrLessEquals(const Offset(120, 100)),
    ]);
    expect(frame.topCenter, offsetMoreOrLessEquals(const Offset(160, 140)));
    expect(SelectionFrame.of(page, {'locked', 'missing'}), isNull);
  });

  test('a mixed selection uses its combined axis-aligned bounds', () {
    final frame = SelectionFrame.of(page, {'object', 'ink'})!;
    expect(frame.center, const Offset(84, 99));
    expect(frame.size, const Size(152, 162));
    expect(frame.rotation, 0);
  });

  test('resizing preserves the opposite corner of a rotated object', () {
    const anchor = Offset(160, 100);
    final preview = SelectionFrame.of(page, {
      'object',
    })!.scaledFrom(anchor, 1.5);
    final resized = SelectionOperations.scale(
      page,
      {'object', 'locked'},
      1.5,
      pivot: anchor,
    );
    final result = SelectionFrame.of(resized, {'object'})!;
    expect(preview.center, const Offset(130, 160));
    expect(preview.size, const Size(120, 60));
    expect(result.center, preview.center);
    expect(result.size, preview.size);
    expect(result.rotation, object.rotation);
    expect(result.corners.first, offsetMoreOrLessEquals(anchor));
    expect(resized.objects.first.fontSize, 24);
    expect(resized.objects.last, same(locked));
  });

  test(
    'rotating with a pivot moves the center and preserves audio metadata',
    () {
      const pivot = Offset(100, 120);
      final transformed = SelectionOperations.rotate(
        page,
        {'object', 'ink'},
        math.pi / 2,
        pivot: pivot,
      );
      final result = SelectionFrame.of(transformed, {'object'})!;
      expect(result.center, offsetMoreOrLessEquals(const Offset(80, 160)));
      expect(result.rotation, math.pi);
      final newInk = transformed.strokes.single;
      expect(newInk.id, stroke.id);
      expect(newInk.audioRecordingId, 'audio');
      expect(newInk.audioOffsetMs, 125);
      expect(newInk.points.first.pressure, .25);
      expect(newInk.points.first.x, closeTo(200, .0001));
      expect(newInk.points.first.y, closeTo(30, .0001));
    },
  );

  test('frame rotation keeps the center and size even for a point frame', () {
    const frame = SelectionFrame(center: Offset(100, 120), size: Size.zero);
    final transformed = frame.scaledFrom(frame.center, 2).rotatedBy(math.pi);
    expect(transformed.center, frame.center);
    expect(transformed.size, Size.zero);
    expect(transformed.corners, List.filled(4, frame.center));
    expect(transformed.rotation, math.pi);
  });
}
