import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

enum ToolbarDock { top, left, right }

// Keep the retired actions so layouts saved by earlier versions can be read.
enum ToolbarAction {
  pen,
  highlighter,
  eraser,
  selection,
  color,
  width,
  penSettings,
  undo,
  redo,
  paper,
  applyPaper,
  text,
  image,
  latex,
  link,
  elements,
  templates,
  search,
  study,
  audio,
  deleteSelection,
  shapes,
}

const toolbarLabels = <ToolbarAction, String>{
  ToolbarAction.pen: 'Lápiz',
  ToolbarAction.highlighter: 'Resaltador',
  ToolbarAction.eraser: 'Borrador',
  ToolbarAction.text: 'Insertar texto',
  ToolbarAction.shapes: 'Formas',
  ToolbarAction.selection: 'Selección',
  ToolbarAction.color: 'Color de tinta',
  ToolbarAction.width: 'Grosor de tinta',
  ToolbarAction.undo: 'Deshacer',
  ToolbarAction.redo: 'Rehacer',
  ToolbarAction.image: 'Insertar imagen',
  ToolbarAction.latex: 'Insertar fórmula LaTeX',
  ToolbarAction.link: 'Enlace a otro apunte',
  ToolbarAction.elements: 'Elementos reutilizables',
  ToolbarAction.templates: 'Plantillas',
  ToolbarAction.search: 'Buscar en el apunte',
  ToolbarAction.audio: 'Grabación de clase',
};

const toolbarInkPalette = <int, String>{
  0xff202020: 'Grafito',
  0xff24584b: 'Verde',
  0xff284cad: 'Azul',
  0xffc14747: 'Rojo',
  0xffe9ba3b: 'Amarillo',
  0xff8553aa: 'Violeta',
};
const toolbarQuickColorLimit = 3;
const defaultToolbarQuickColors = [0xff202020, 0xff284cad, 0xffc14747];

class ToolbarLayout {
  static const _version = 3;

  ToolbarLayout({
    required List<ToolbarAction> order,
    required Set<ToolbarAction> visible,
    this.dock = ToolbarDock.top,
    Iterable<int> quickColors = defaultToolbarQuickColors,
  }) : order = List.unmodifiable(order.where(toolbarLabels.containsKey)),
       visible = Set.unmodifiable(visible.where(toolbarLabels.containsKey)),
       quickColors = List.unmodifiable(
         quickColors
             .where(toolbarInkPalette.containsKey)
             .toSet()
             .take(toolbarQuickColorLimit),
       ) {
    if (this.order.length != toolbarLabels.length ||
        this.order.toSet().length != this.order.length) {
      throw const FormatException('Orden de barra inválido');
    }
  }
  factory ToolbarLayout.defaults() => ToolbarLayout(
    order: toolbarLabels.keys.toList(),
    visible: const {
      ToolbarAction.pen,
      ToolbarAction.highlighter,
      ToolbarAction.eraser,
      ToolbarAction.text,
      ToolbarAction.shapes,
      ToolbarAction.selection,
      ToolbarAction.color,
      ToolbarAction.width,
      ToolbarAction.undo,
      ToolbarAction.redo,
    },
  );
  final List<ToolbarAction> order;
  final Set<ToolbarAction> visible;
  final ToolbarDock dock;
  final List<int> quickColors;
  ToolbarLayout copyWith({
    List<ToolbarAction>? order,
    Set<ToolbarAction>? visible,
    ToolbarDock? dock,
    Iterable<int>? quickColors,
  }) => ToolbarLayout(
    order: order ?? this.order,
    visible: visible ?? this.visible,
    dock: dock ?? this.dock,
    quickColors: quickColors ?? this.quickColors,
  );
  Map<String, Object> toJson() => {
    'version': _version,
    'dock': dock.name,
    'order': order.map((v) => v.name).toList(),
    'visible': visible.map((v) => v.name).toList(),
    'quickColors': quickColors,
  };
  factory ToolbarLayout.fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    if (version != 1 && version != 2 && version != _version) {
      throw const FormatException('Versión de barra inválida');
    }
    final storedColors = json['quickColors'];
    final order = (json['order'] as List)
        .map((v) => ToolbarAction.values.byName(v as String))
        .where(toolbarLabels.containsKey)
        .toList();
    final visible = (json['visible'] as List)
        .map((v) => ToolbarAction.values.byName(v as String))
        .toSet();
    final defaultOrder = toolbarLabels.keys.toList();
    if (version == 1 &&
        !visible.contains(ToolbarAction.text) &&
        order.remove(ToolbarAction.text)) {
      final textPosition = defaultOrder.indexOf(ToolbarAction.text);
      order.insert(textPosition.clamp(0, order.length), ToolbarAction.text);
      visible.add(ToolbarAction.text);
    }
    if (version != _version && !order.contains(ToolbarAction.shapes)) {
      final shapesPosition = defaultOrder.indexOf(ToolbarAction.shapes);
      order.insert(shapesPosition.clamp(0, order.length), ToolbarAction.shapes);
      visible.add(ToolbarAction.shapes);
    }
    return ToolbarLayout(
      dock: ToolbarDock.values.byName(json['dock'] as String),
      order: order,
      visible: visible,
      quickColors: storedColors is List
          ? storedColors.whereType<int>()
          : defaultToolbarQuickColors,
    );
  }
}

class ToolbarPreferencesController extends ChangeNotifier {
  ToolbarPreferencesController._(this.file, this._layout);
  final File file;
  ToolbarLayout _layout;
  ToolbarLayout get layout => _layout;
  Future<void> _writes = Future.value();
  static Future<ToolbarLayout> _read(File file) async {
    try {
      return ToolbarLayout.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return ToolbarLayout.defaults();
    }
  }

  static Future<ToolbarPreferencesController> open(String root) async {
    final file = File('$root/toolbar.json');
    return ToolbarPreferencesController._(file, await _read(file));
  }

  Future<void> reload() async {
    await _writes;
    _layout = await _read(file);
    notifyListeners();
  }

  Future<void> update(ToolbarLayout layout) {
    _layout = layout;
    notifyListeners();
    return _writes = _writes.catchError((Object _) {}).then((_) async {
      await file.parent.create(recursive: true);
      final staged = File('${file.path}.${const Uuid().v4()}.tmp');
      try {
        await staged.writeAsString(jsonEncode(layout.toJson()), flush: true);
        await staged.rename(file.path);
      } finally {
        if (await staged.exists()) await staged.delete();
      }
    });
  }
}
