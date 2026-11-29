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

Future<void> _openTools(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Más herramientas'));
  await tester.pumpAndSettle();
}

void main() {
  late EditorController controller;
  late MemoryAssets assets;
  late MemoryRepository repository;
  Uint8List? systemImage;

  Future<void> open(WidgetTester tester) async {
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
      switch (call.method) {
        case 'readImage':
          return systemImage;
        case 'writeImage':
          systemImage = call.arguments as Uint8List;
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
    await tester.tap(paste);
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    // Give the decoder isolate time to respond and drain Flutter's fake clock.
    while ((!controller.canUndo || controller.saving) &&
        DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(controller.canUndo, isTrue);
    expect(controller.saving, isFalse);
    await tester.pumpAndSettle();
  }

  Future<Finder> showTool(WidgetTester tester, String tooltip) async {
    await _openTools(tester);
    final action = find.byTooltip(tooltip);
    expect(action, findsOneWidget);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    return action;
  }

  testWidgets('pastes a system image as an editable, saved page object', (
    tester,
  ) async {
    systemImage = img.encodeJpg(img.Image(width: 80, height: 40));
    await open(tester);
    await pasteAndWaitForSave(tester, await showTool(tester, 'Pegar imagen'));

    final savedBook = await repository.load(controller.notebook.id);
    final object = savedBook!.pages.single.objects.single;
    expect(object.kind, PageObjectKind.image);
    expect(object.width, 80);
    expect(object.height, 40);
    final storedPng = await assets.read(object.assetId!);
    expect(img.decodePng(storedPng)?.width, 80);

    systemImage = null;
    await tester.tap(await showTool(tester, 'Copiar selección'));
    await tester.pumpAndSettle();
    expect(systemImage, storedPng);

    systemImage = img.encodePng(img.Image(width: 50, height: 50));
    final box = tester.renderObject<RenderBox>(find.byType(PaperCanvas));
    await tester.longPressAt(box.localToGlobal(const Offset(142, 216)));
    await tester.pumpAndSettle();
    expect(find.text('Pegar imagen'), findsOneWidget);
    await tester.tap(find.text('Pegar selección'));
    await tester.pumpAndSettle();
    final objects = controller.notebook.pages.single.objects;
    expect(objects, hasLength(2));
    expect(objects.last.assetId, object.assetId);
    expect(objects.last.id, isNot(object.id));

    await tester.tap(find.byTooltip('Deshacer'));
    await tester.pumpAndSettle();
    expect(controller.notebook.pages.single.objects, hasLength(1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('pasting without an image leaves the notebook untouched', (
    tester,
  ) async {
    systemImage = null;
    await open(tester);
    await tester.tap(await showTool(tester, 'Pegar imagen'));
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
    final box = tester.renderObject<RenderBox>(find.byType(PaperCanvas));
    const point = Offset(142, 216);
    await tester.longPressAt(box.localToGlobal(point));
    await tester.pumpAndSettle();

    final paste = find.text('Pegar');
    expect(paste, findsOneWidget);
    expect(find.text('Insertar imagen'), findsOneWidget);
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
