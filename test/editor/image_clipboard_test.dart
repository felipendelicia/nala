import 'dart:math' as math;

import 'package:apuntes/document/page_object.dart';
import 'package:apuntes/editor/editor_controller.dart';
import 'package:apuntes/editor/editor_screen.dart';
import 'package:apuntes/editor/paper_canvas.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../support/fixtures.dart';
import '../support/memory_repository.dart';

const _channel = MethodChannel('nala/image-clipboard');
final _sheetMenuItems = find.byWidgetPredicate(
  (widget) => widget is PopupMenuItem,
);

Future<void> _holdSheet(
  WidgetTester tester,
  Offset point, {
  PointerDeviceKind kind = PointerDeviceKind.stylus,
}) async {
  final box = tester.renderObject<RenderBox>(find.byType(PaperCanvas));
  await tester.longPressAt(box.localToGlobal(point), kind: kind);
  await tester.pumpAndSettle();
}

void main() {
  late EditorController controller;
  late MemoryAssets assets;
  late MemoryRepository repository;
  Uint8List? systemImage;
  int? systemImageCopyTime;

  Future<void> open(WidgetTester tester) async {
    systemImageCopyTime = null;
    assets = MemoryAssets();
    repository = MemoryRepository();
    var revision = 0;
    controller = EditorController(
      notebook: fixtureNotebook(),
      repository: repository,
      deviceId: 'test',
      newId: () => 'revision-${revision++}',
      now: () => DateTime.utc(2026),
    );
    addTearDown(controller.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      switch (call.method) {
        case 'readImage':
          final currentCopyTime = args?['internalCopyTime'] as int?;
          final publishedAt = systemImageCopyTime;
          if (currentCopyTime != null &&
              publishedAt != null &&
              publishedAt <= currentCopyTime) {
            return null;
          }
          return systemImage;
        case 'writeImage':
          systemImage = args!['bytes'] as Uint8List;
          systemImageCopyTime = args['internalCopyTime'] as int;
          return null;
        default:
          throw MissingPluginException();
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(controller: controller, assets: assets),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pasteAndWaitForSave(WidgetTester tester, Finder paste) async {
    final before = controller.notebook.pages.single.objects.length;
    await tester.tap(paste);
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    // Give the decoder isolate time to respond and drain Flutter's fake clock.
    while ((controller.notebook.pages.single.objects.length <= before ||
            controller.saving) &&
        DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(controller.notebook.pages.single.objects, hasLength(before + 1));
    expect(controller.saving, isFalse);
    await tester.pumpAndSettle();
  }

  testWidgets('pastes a system image as an editable, saved page object', (
    tester,
  ) async {
    systemImage = img.encodeJpg(img.Image(width: 80, height: 40));
    await open(tester);
    const point = Offset(142, 216);
    await _holdSheet(tester, point);
    final paste = find.text('Pegar');
    expect(paste, findsOneWidget);
    expect(_sheetMenuItems, findsOneWidget);
    expect(controller.notebook.pages.single.strokes, hasLength(1));
    expect(controller.canUndo, isFalse);
    await pasteAndWaitForSave(tester, paste);

    final savedBook = await repository.load(controller.notebook.id);
    final object = savedBook!.pages.single.objects.single;
    expect(object.kind, PageObjectKind.image);
    expect(object.width, 80);
    expect(object.height, 40);
    expect(object.x, closeTo(point.dx, .01));
    expect(object.y, closeTo(point.dy, .01));
    final storedPng = await assets.read(object.assetId!);
    expect(img.decodePng(storedPng)?.width, 80);
    expect(find.text('Editar texto'), findsNothing);

    final box = tester.renderObject<RenderBox>(find.byType(PaperCanvas));
    final anchor = box.localToGlobal(point);
    final corner = tester.getCenter(
      find.byKey(const ValueKey('selection-handle-2')),
    );
    final resize = await tester.startGesture(
      corner,
      kind: PointerDeviceKind.stylus,
    );
    await resize.moveTo(anchor + (corner - anchor) * 1.4);
    await tester.pump();
    expect(controller.notebook.pages.single.objects.single.width, 80);
    final preview = tester.widget<PaperCanvas>(find.byType(PaperCanvas)).page;
    expect(preview.objects.single.width, closeTo(112, .01));
    await resize.up();
    await tester.pumpAndSettle();
    final resized = controller.notebook.pages.single.objects.single;
    expect(resized.width, closeTo(112, .01));
    expect(resized.height, closeTo(56, .01));
    expect(resized.x, closeTo(point.dx, .01));
    expect(resized.y, closeTo(point.dy, .01));

    final rotate = tester.getCenter(
      find.byKey(const ValueKey('selection-handle-4')),
    );
    final center = box.localToGlobal(
      Offset(resized.x + resized.width / 2, resized.y + resized.height / 2),
    );
    final arm = rotate - center;
    const angle = .6;
    final turned = Offset(
      arm.dx * math.cos(angle) - arm.dy * math.sin(angle),
      arm.dx * math.sin(angle) + arm.dy * math.cos(angle),
    );
    final rotation = await tester.startGesture(
      rotate,
      kind: PointerDeviceKind.stylus,
    );
    await rotation.moveTo(center + turned);
    await rotation.up();
    await tester.pumpAndSettle();
    expect(
      controller.notebook.pages.single.objects.single.rotation,
      closeTo(angle, .01),
    );
    expect(controller.notebook.pages.single.strokes, hasLength(1));

    systemImage = null;
    await _holdSheet(
      tester,
      Offset(resized.x + resized.width / 2, resized.y + resized.height / 2),
    );
    expect(find.text('Cortar'), findsOneWidget);
    expect(find.text('Duplicar'), findsOneWidget);
    expect(find.text('Eliminar'), findsOneWidget);
    expect(_sheetMenuItems, findsNWidgets(4));
    expect(find.text('Pegar'), findsNothing);
    expect(find.text('Pegar imagen'), findsNothing);
    expect(find.text('Insertar imagen'), findsNothing);
    await tester.tap(find.text('Copiar'));
    await tester.pumpAndSettle();
    expect(systemImage, storedPng);

    await tester.tap(find.byTooltip('Lápiz'));
    await tester.pumpAndSettle();
    await _holdSheet(tester, const Offset(260, 280));
    expect(_sheetMenuItems, findsOneWidget);
    await tester.tap(find.text('Pegar'));
    await tester.pumpAndSettle();
    final objects = controller.notebook.pages.single.objects;
    expect(objects, hasLength(2));
    expect(objects.last.assetId, object.assetId);
    expect(objects.last.id, isNot(object.id));
    expect(objects.last.width, closeTo(resized.width, .01));
    expect(objects.last.rotation, closeTo(angle, .01));

    await tester.tap(find.byTooltip('Deshacer'));
    await tester.pumpAndSettle();
    expect(controller.notebook.pages.single.objects, hasLength(1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('pasting without an image leaves the notebook untouched', (
    tester,
  ) async {
    systemImage = null;
    await open(tester);
    await _holdSheet(tester, const Offset(142, 216));
    await tester.tap(find.text('Pegar'));
    await tester.pumpAndSettle();

    expect(find.text('No hay una imagen en el portapapeles.'), findsOneWidget);
    expect(controller.notebook.pages.single.objects, isEmpty);
    expect(controller.canUndo, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('holding a finger on a sheet pastes at the pressed point', (
    tester,
  ) async {
    systemImage = img.encodePng(img.Image(width: 60, height: 40));
    await open(tester);
    const point = Offset(142, 216);
    await _holdSheet(tester, point, kind: PointerDeviceKind.touch);

    final paste = find.text('Pegar');
    expect(paste, findsOneWidget);
    expect(find.text('Insertar imagen'), findsNothing);
    await pasteAndWaitForSave(tester, paste);
    final pasted = controller.notebook.pages.single.objects.single;
    expect(pasted.x, closeTo(point.dx, .01));
    expect(pasted.y, closeTo(point.dy, .01));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a finger drag and a two-finger hold leave the menu closed', (
    tester,
  ) async {
    systemImage = null;
    await open(tester);
    final box = tester.renderObject<RenderBox>(find.byType(PaperCanvas));
    final start = box.localToGlobal(const Offset(142, 216));
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(0, 36));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    expect(find.text('Pegar'), findsNothing);
    expect(box.localToGlobal(const Offset(142, 216)).dy, greaterThan(start.dy));
    await finger.up();

    final first = await tester.startGesture(start);
    final second = await tester.startGesture(start + const Offset(80, 0));
    await second.up();
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    expect(find.text('Pegar'), findsNothing);
    await first.up();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
