import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../document/notebook.dart';
import '../document/page_object.dart';
import '../document/notebook_recording.dart';
import 'stroke_geometry.dart';

/// The selection outline in page coordinates, with object-local corner order.
class SelectionFrame {
  const SelectionFrame({
    required this.center,
    required this.size,
    this.rotation = 0,
  });

  final Offset center;
  final Size size;
  final double rotation;

  Offset get _halfHeight =>
      Offset(-math.sin(rotation), math.cos(rotation)) * (size.height / 2);

  List<Offset> get corners {
    final right =
        Offset(math.cos(rotation), math.sin(rotation)) * (size.width / 2);
    final down = _halfHeight;
    return [
      center - right - down,
      center + right - down,
      center + right + down,
      center - right + down,
    ];
  }

  Offset get topCenter => center - _halfHeight;

  SelectionFrame scaledFrom(Offset anchor, double factor) => SelectionFrame(
    center: anchor + (center - anchor) * factor,
    size: size * factor,
    rotation: rotation,
  );

  SelectionFrame rotatedBy(double radians) =>
      SelectionFrame(center: center, size: size, rotation: rotation + radians);

  static SelectionFrame? of(NotebookPage page, Set<String> ids) {
    ids = SelectionOperations.editableIds(page, ids);
    if (ids.length == 1 && !page.strokes.any((s) => ids.contains(s.id))) {
      final object = page.objects
          .where((o) => !o.locked && ids.contains(o.id))
          .singleOrNull;
      if (object != null) {
        return SelectionFrame(
          center: _objectCenter(object),
          size: Size(object.width, object.height),
          rotation: object.rotation,
        );
      }
    }
    final bounds = SelectionOperations.bounds(page, ids);
    return bounds == null
        ? null
        : SelectionFrame(center: bounds.center, size: bounds.size);
  }
}

Offset _objectCenter(PageObject object) =>
    Offset(object.x + object.width / 2, object.y + object.height / 2);

class SelectionOperations {
  static Set<String> editableIds(NotebookPage page, Set<String> ids) => {
    for (final stroke in page.strokes)
      if (ids.contains(stroke.id)) stroke.id,
    for (final object in page.objects)
      if (!object.locked && ids.contains(object.id)) object.id,
  };
  static Rect objectBounds(PageObject o) {
    final c = math.cos(o.rotation).abs(), s = math.sin(o.rotation).abs();
    return Rect.fromCenter(
      center: _objectCenter(o),
      width: o.width * c + o.height * s,
      height: o.width * s + o.height * c,
    );
  }

  static Rect? bounds(NotebookPage page, Set<String> ids) {
    Rect? result;
    void add(Rect r) {
      result = result?.expandToInclude(r) ?? r;
    }

    for (final s in page.strokes) {
      if (ids.contains(s.id)) add(StrokeGeometry.bounds(s));
    }
    for (final o in page.objects) {
      if (ids.contains(o.id)) add(objectBounds(o));
    }
    return result;
  }

  static Set<String> within(NotebookPage page, Rect rect) => {
    for (final s in page.strokes)
      if (StrokeGeometry.bounds(s).overlaps(rect)) s.id,
    for (final o in page.objects)
      if (!o.locked && objectBounds(o).overlaps(rect)) o.id,
  };
  static NotebookPage remove(NotebookPage page, Set<String> ids) =>
      page.copyWith(
        strokes: page.strokes.where((s) => !ids.contains(s.id)).toList(),
        objects: page.objects
            .where((o) => o.locked || !ids.contains(o.id))
            .toList(),
      );
  static NotebookPage translate(
    NotebookPage page,
    Set<String> ids,
    Offset delta,
  ) {
    ids = editableIds(page, ids);
    final r = bounds(page, ids);
    if (r == null) return page;
    // Content can be larger than the paper; keep at least its origin reachable.
    final dx = delta.dx.clamp(-r.left, math.max(-r.left, page.width - r.right));
    final dy = delta.dy.clamp(-r.top, math.max(-r.top, page.height - r.bottom));
    return page.copyWith(
      strokes: page.strokes
          .map(
            (s) => ids.contains(s.id)
                ? s.copyWith(
                    points: [
                      for (final p in s.points)
                        InkPoint(
                          x: p.x + dx,
                          y: p.y + dy,
                          pressure: p.pressure,
                        ),
                    ],
                  )
                : s,
          )
          .toList(),
      objects: page.objects
          .map(
            (o) =>
                ids.contains(o.id) ? o.copyWith(x: o.x + dx, y: o.y + dy) : o,
          )
          .toList(),
    );
  }

  static NotebookPage recolor(NotebookPage page, Set<String> ids, int color) =>
      page.copyWith(
        strokes: page.strokes
            .map((s) => ids.contains(s.id) ? s.copyWith(argb: color) : s)
            .toList(),
        objects: page.objects
            .map(
              (o) =>
                  !o.locked &&
                      ids.contains(o.id) &&
                      o.kind == PageObjectKind.text
                  ? o.copyWith(argb: color)
                  : o,
            )
            .toList(),
      );
  static NotebookPage scale(
    NotebookPage page,
    Set<String> ids,
    double factor, {
    Offset? pivot,
  }) {
    if (!factor.isFinite || factor <= 0 || factor > 8) {
      throw ArgumentError.value(factor);
    }
    ids = editableIds(page, ids);
    final r = bounds(page, ids);
    if (r == null) return page;
    final origin = pivot ?? r.topLeft;
    return page.copyWith(
      strokes: page.strokes
          .map(
            (s) => ids.contains(s.id)
                ? s.copyWith(
                    width: s.width * factor,
                    points: [
                      for (final p in s.points)
                        InkPoint(
                          x: origin.dx + (p.x - origin.dx) * factor,
                          y: origin.dy + (p.y - origin.dy) * factor,
                          pressure: p.pressure,
                        ),
                    ],
                  )
                : s,
          )
          .toList(),
      objects: page.objects
          .map(
            (o) => ids.contains(o.id)
                ? o.copyWith(
                    x: origin.dx + (o.x - origin.dx) * factor,
                    y: origin.dy + (o.y - origin.dy) * factor,
                    width: o.width * factor,
                    height: o.height * factor,
                    fontSize: o.fontSize * factor,
                  )
                : o,
          )
          .toList(),
    );
  }

  static NotebookPage rotate(
    NotebookPage page,
    Set<String> ids,
    double radians, {
    Offset? pivot,
  }) {
    if (!radians.isFinite) throw ArgumentError.value(radians);
    ids = editableIds(page, ids);
    final r = bounds(page, ids);
    if (r == null) return page;
    final origin = pivot ?? r.center;
    final cosine = math.cos(radians), sine = math.sin(radians);
    Offset rotatePoint(Offset p) {
      final d = p - origin;
      return origin +
          Offset(d.dx * cosine - d.dy * sine, d.dx * sine + d.dy * cosine);
    }

    return page.copyWith(
      strokes: page.strokes
          .map(
            (s) => ids.contains(s.id)
                ? s.copyWith(
                    points: s.points.map((p) {
                      final q = rotatePoint(Offset(p.x, p.y));
                      return InkPoint(x: q.dx, y: q.dy, pressure: p.pressure);
                    }).toList(),
                  )
                : s,
          )
          .toList(),
      objects: page.objects.map((o) {
        if (!ids.contains(o.id)) return o;
        final center = rotatePoint(_objectCenter(o));
        return o.copyWith(
          x: center.dx - o.width / 2,
          y: center.dy - o.height / 2,
          rotation: o.rotation + radians,
        );
      }).toList(),
    );
  }
}

class SelectionClipboard {
  static final _libraries = Expando<SelectionClipboard>();
  static SelectionClipboard forLibrary(Object key) =>
      _libraries[key] ??= SelectionClipboard();
  List<InkStroke> _strokes = [];
  List<PageObject> _objects = [];
  List<NotebookRecording> recordings = [];
  Rect? _bounds;
  int? _capturedAt;
  int? get capturedAt => _capturedAt;
  bool get isEmpty => _strokes.isEmpty && _objects.isEmpty;
  String get text => _objects
      .where((o) => o.kind == PageObjectKind.text)
      .map((o) => o.text)
      .join('\n');
  void capture(
    NotebookPage page,
    Set<String> ids, {
    List<NotebookRecording> recordings = const [],
    bool forCut = false,
  }) {
    if (forCut) ids = SelectionOperations.editableIds(page, ids);
    _strokes = page.strokes.where((s) => ids.contains(s.id)).toList();
    _objects = page.objects.where((o) => ids.contains(o.id)).toList();
    _capturedAt = isEmpty ? null : DateTime.now().millisecondsSinceEpoch;
    _bounds = SelectionOperations.bounds(page, ids);
    final references = _strokes
        .map((s) => s.audioRecordingId)
        .whereType<String>()
        .toSet();
    this.recordings = recordings
        .where((r) => references.contains(r.id))
        .toList();
  }

  NotebookPage paste(
    NotebookPage page,
    Offset position, {
    required String Function() newId,
  }) {
    if (isEmpty || _bounds == null) return page;
    final ids = <String>{};
    final available = recordings.map((r) => r.id).toSet();
    final strokes = _strokes.map((s) {
      final id = newId();
      ids.add(id);
      return available.contains(s.audioRecordingId)
          ? s.copyWith(id: id)
          : s.copyWith(id: id, audioRecordingId: null, audioOffsetMs: null);
    }).toList();
    final objects = _objects.map((o) {
      final id = newId();
      ids.add(id);
      return o.copyWith(id: id, locked: false);
    }).toList();
    return SelectionOperations.translate(
      page.copyWith(
        strokes: [...page.strokes, ...strokes],
        objects: [...page.objects, ...objects],
      ),
      ids,
      position - _bounds!.topLeft,
    );
  }
}
