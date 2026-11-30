import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'package:pdfrx_engine/pdfrx_engine.dart' show PdfPasswordException;
import '../ai/chat_gpt_client.dart';
import '../ai/chat_gpt_logo.dart';
import '../ai/notebook_chat_store.dart';
import '../ai/notebook_study_panel.dart';
import '../ai/notebook_study_service.dart';
import '../document/deferred_notebook_page.dart';
import '../document/notebook.dart';
import '../document/page_object.dart';
import 'advanced_toolbar.dart';
import 'toolbar_preferences.dart';
import 'toolbar_settings_dialog.dart';
import '../elements/element_store.dart';
import '../elements/element_picker.dart';
import '../links/page_link_picker.dart';
import '../document/page_link.dart';
import '../media/image_editor.dart';
import '../media/image_clipboard.dart';
import '../media/latex_editor.dart';
import 'shape_tools.dart';
import 'selection_operations.dart';
import 'selection_handles.dart';
import 'pen_favorites.dart';
import 'text_object_dialog.dart';
import '../media/image_import.dart';
import '../templates/template_store.dart';
import '../templates/template_picker.dart';
import '../search/notebook_search_dialog.dart';
import '../search/search_service.dart';
import '../audio/notebook_audio_session.dart';
import '../audio/recording_panel.dart';
import '../document/page_comment.dart';
import '../document/asset_store.dart';
import '../audio/audio_service.dart';
import '../audio/comment_audio_player.dart';
import 'comment_dialog.dart';
import 'comments_panel.dart';
import '../ui/app_theme.dart';
import '../ui/fullscreen.dart';
import 'editor_controller.dart';
import 'editor_toolbar.dart';
import 'draft_ink.dart';
import 'pen_preferences.dart';
import 'stylus_button_bridge.dart';
import 'zoom_controls.dart';
import 'input_router.dart';
import 'markdown_sheet.dart';
import 'page_actions_dialog.dart';
import 'page_panel.dart';
import 'page_layout.dart';
import 'paper_canvas.dart';
import 'stroke_geometry.dart';
import 'viewport.dart' as paper;
import '../pdf/document_files.dart';
import '../pdf/pdf_service.dart';
import '../pdf/pdf_share.dart';
import '../pdf/pdf_export_service.dart';
import '../pdf/pdf_page_background.dart';
import '../pdf/password_dialog.dart';
import '../account/cloud_controller.dart';
import '../account/cloud_panel.dart';
import '../sync/sync_state.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.controller,
    this.pdf,
    this.files,
    this.share,
    this.assets,
    this.audio,
    this.audioDirectory,
    this.cloud,
    this.penPreferences,
    this.toolbarPreferences,
    this.chatGpt,
    this.chatStore,
    this.studyService,
    this.onOpenLink,
    this.requestedPageId,
    this.navigationRequest = 0,
    this.active = true,
    this.workspaceManaged = false,
    this.onClose,
    this.onCloseDeleted,
    this.onFocus,
    this.onOpenNotebook,
    this.onSplitView,
    this.splitView = false,
    this.registerClose,
    this.registerDismissChatGpt,
    this.initialPageIndex = 0,
    this.storageRoot,
  });
  final EditorController controller;
  final PdfService? pdf;
  final DocumentFiles? files;
  final PdfShare? share;
  final AssetStore? assets;
  final AudioDevice? audio;
  final String? audioDirectory;
  final CloudController? cloud;
  final PenPreferencesController? penPreferences;
  final ToolbarPreferencesController? toolbarPreferences;
  final ChatGptClient? chatGpt;
  final NotebookChatStore? chatStore;
  final NotebookStudyService? studyService;
  final ValueChanged<PageLink>? onOpenLink;
  final String? requestedPageId;
  final int navigationRequest;
  final bool active, workspaceManaged, splitView;
  final VoidCallback? onClose, onFocus, onOpenNotebook, onSplitView;
  final VoidCallback? onCloseDeleted;
  final ValueChanged<Future<void> Function()>? registerClose;
  final ValueChanged<bool Function()>? registerDismissChatGpt;
  final int initialPageIndex;
  final String? storageRoot;
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

enum _SheetMenuAction { paste, copy, cut, duplicate, delete }

class _EditorScreenState extends State<EditorScreen>
    with WidgetsBindingObserver {
  bool allowPop = false, closing = false, showPages = false;
  bool disposing = false, reading = false, inputActive = true;
  bool exporting = false, choosingShare = false;
  Notebook? exportedSnapshot;
  Uint8List? exportedBytes;
  bool showComments = false, placingComment = false, commentOpen = false;
  bool showChatGpt = false, openedChatGpt = false;
  bool chatWasDocked = false;
  Future<void>? studyRequest;
  final chatFocus = FocusScopeNode(debugLabel: 'ChatGPT');
  bool get hasChatGpt =>
      widget.chatGpt != null &&
      widget.chatStore != null &&
      widget.studyService != null;
  bool get dockChatGpt =>
      MediaQuery.sizeOf(context).width >=
      900 +
          (showPages ? 170 : 0) +
          (showComments ? 288 : 0) +
          (showRecording ? 320 : 0);
  static const chatPanelWidth = 380.0;
  bool remoteDirty = false, refreshingRemote = false;
  StreamSubscription<Set<String>>? remoteNotebookChanges;
  bool get canReceiveRemote =>
      mounted &&
      !disposing &&
      !closing &&
      !exporting &&
      !choosingShare &&
      !commentOpen &&
      !router.isWriting &&
      selectionDrag == null &&
      _pageNavigationDrag == null &&
      start == null &&
      !widget.controller.saving;
  @override
  void initState() {
    super.initState();
    pageIndex = widget.initialPageIndex.clamp(
      0,
      widget.controller.notebook.pages.length - 1,
    );
    widget.registerClose?.call(prepareClose);
    widget.registerDismissChatGpt?.call(dismissChatGpt);
    unawaited(loadFavorites());
    unawaited(loadToolbarPreferences());
    readPenSettings();
    widget.penPreferences?.addListener(penSettingsChanged);
    WidgetsBinding.instance.addObserver(this);
    chatFocus.addListener(chatFocusChanged);
    if (widget.active) startButtonBridge();
    listenForRemoteChanges();
    widget.controller.addListener(localSettled);
    rememberPageFocus();
    unawaited(checkInitialDeletion());
  }

  void startButtonBridge() {
    buttonBridge.start(
      onButton: (pressed) {
        // Releases update the physical latch even while a modal covers us.
        if (acceptShortcut || !pressed) router.stylusButton(pressed);
      },
      onReset: () => router.reset(),
      onAvailability: (available) {
        if (mounted && !disposing) router.nativeButtonEvents = available;
      },
    );
  }

  @override
  void didUpdateWidget(EditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.penPreferences != widget.penPreferences) {
      oldWidget.penPreferences?.removeListener(penSettingsChanged);
      widget.penPreferences?.addListener(penSettingsChanged);
      penSettingsChanged();
    }
    if (oldWidget.cloud != widget.cloud) {
      oldWidget.cloud?.removeListener(retryRemoteWhenSynced);
      listenForRemoteChanges();
    }
    if (oldWidget.navigationRequest != widget.navigationRequest) {
      final requestedId = widget.requestedPageId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.requestedPageId != requestedId) return;
        final index = controller.notebook.pages.indexWhere(
          (p) => p.id == requestedId,
        );
        if (index >= 0) changePage(index);
      });
    }
    if (oldWidget.active != widget.active) {
      if (widget.active) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.active) editorFocus.requestFocus();
        });
        startButtonBridge();
        unawaited(loadFavorites());
      } else {
        router.reset();
        editorFocus.unfocus();
        buttonBridge.dispose();
        unawaited(suspendNotebookAudio());
        unawaited(audioPlayer?.stop());
      }
    }
  }

  EditorController get controller => widget.controller;
  NotebookPage get currentPage => page;

  String? get root =>
      widget.storageRoot ?? widget.penPreferences?.file.parent.path;
  AssetStore? get assets => widget.assets ?? widget.pdf?.assets;
  ToolbarPreferencesController? toolbarPreferences;
  bool ownsToolbarPreferences = false;
  final _toolbarPaneKey = GlobalKey();
  final _toolbarGripKey = GlobalKey();
  final _floatingToolbarPosition = ValueNotifier(Offset.zero);
  bool _toolbarFloating = false;
  Offset _toolbarGrabOffset = Offset.zero;
  static const _minimumFloatingToolbarWidth = 44.0 + 48.0 + 8.0 + 48.0;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  ToolbarLayout get toolbarLayout =>
      toolbarPreferences?.layout ?? ToolbarLayout.defaults();
  void toolbarChanged() {
    if (mounted && !disposing) setState(() {});
  }

  Future<void> loadToolbarPreferences() async {
    final loaded =
        widget.toolbarPreferences ??
        (root == null ? null : await ToolbarPreferencesController.open(root!));
    if (loaded == null) return;
    final owned = widget.toolbarPreferences == null;
    if (!mounted || disposing) {
      if (owned) loaded.dispose();
      return;
    }
    ownsToolbarPreferences = owned;
    toolbarPreferences = loaded..addListener(toolbarChanged);
    setState(() {});
  }

  Future<void> customizeToolbar() async {
    router.reset();
    final value = await showToolbarSettings(context, toolbarLayout);
    if (!mounted || value == null) return;
    try {
      await toolbarPreferences?.update(value);
    } catch (_) {
      message('La barra cambió, pero no se pudo guardar el ajuste.');
    }
  }

  void _grabToolbar(LongPressStartDetails details) {
    if (!widget.active) return;
    router.reset();
    // The floating bar has four pixels of padding around the grip's hit area.
    _toolbarGrabOffset = details.localPosition + const Offset(4, 4);
    _moveToolbar(details.globalPosition);
    if (!_toolbarFloating) setState(() => _toolbarFloating = true);
  }

  void _moveToolbar(Offset globalPosition) {
    if (!widget.active) return;
    final pane = (_isAndroid ? documentViewportKey : _toolbarPaneKey)
        .currentContext
        ?.findRenderObject();
    if (pane is! RenderBox || !pane.hasSize) return;
    _floatingToolbarPosition.value =
        pane.globalToLocal(globalPosition) - _toolbarGrabOffset;
  }

  void _dockToolbar() {
    router.reset();
    setState(() => _toolbarFloating = false);
  }

  Widget _toolbarGrip({required bool floating}) => Flex(
    direction: floating || toolbarLayout.dock == ToolbarDock.top
        ? Axis.horizontal
        : Axis.vertical,
    mainAxisSize: MainAxisSize.min,
    children: [
      Tooltip(
        message: 'Mover barra de herramientas',
        triggerMode: TooltipTriggerMode.manual,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: GestureDetector(
            key: _toolbarGripKey,
            behavior: HitTestBehavior.opaque,
            onLongPressStart: _grabToolbar,
            onLongPressMoveUpdate: (details) =>
                _moveToolbar(details.globalPosition),
            child: const SizedBox(
              width: 44,
              height: 48,
              child: Icon(Icons.drag_indicator, size: 20),
            ),
          ),
        ),
      ),
      if (floating)
        IconButton(
          tooltip: 'Acoplar barra',
          onPressed: _dockToolbar,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.push_pin_outlined, size: 20),
        ),
    ],
  );

  Widget _floatingToolbar({
    required bool sheetReady,
    double trailingInset = 0,
  }) => Positioned.fill(
    child: LayoutBuilder(
      builder: (context, constraints) {
        const height = 56.0;
        final availableWidth =
            constraints.maxWidth -
            (!_isAndroid && showChatGpt && dockChatGpt ? chatPanelWidth : 0) -
            trailingInset;
        // Keep the grip, dock button and tools menu in view even
        // when the rest of the toolbar needs to scroll.
        if (constraints.maxHeight < height ||
            availableWidth < _minimumFloatingToolbarWidth) {
          return const SizedBox.shrink();
        }
        final width = (availableWidth * .85).clamp(
          _minimumFloatingToolbarWidth,
          640.0,
        );
        return ValueListenableBuilder<Offset>(
          valueListenable: _floatingToolbarPosition,
          builder: (context, position, bar) => Stack(
            children: [
              Positioned(
                left: position.dx.clamp(0.0, availableWidth - width),
                top: position.dy.clamp(0.0, constraints.maxHeight - height),
                width: width,
                height: height,
                child: bar!,
              ),
            ],
          ),
          child: buildToolbar(sheetReady: sheetReady, floating: true),
        );
      },
    ),
  );

  PenFavoritesController? favorites;
  List<PenFavorite> get favoriteValues =>
      favorites?.values ?? PenFavoritesController.defaults();
  late final clipboard = SelectionClipboard.forLibrary(
    assets ?? widget.controller.repository,
  );
  bool pastingImage = false;
  bool get canPasteImage => SystemImageClipboard.supported && assets != null;
  ShapeKind? shape;
  final shapePreview = ValueNotifier<InkStroke?>(null);
  Timer? holdTimer;
  Offset? holdAnchor;
  String? gestureRecordingId;
  int? gestureAudioOffset;
  bool showRecording = false;
  late final NotebookAudioSession? notebookAudio =
      widget.audio != null && assets != null && widget.audioDirectory != null
      ? NotebookAudioSession(
          device: widget.audio!,
          assets: assets!,
          directory: widget.audioDirectory!,
          controller: widget.controller,
        )
      : null;

  Future<void> loadFavorites() async {
    if (root == null) return;
    final loaded = await PenFavoritesController.open(root!);
    if (!mounted || disposing) {
      loaded.dispose();
      return;
    }
    favorites?.dispose();
    setState(() => favorites = loaded);
  }

  void listenForRemoteChanges() {
    unawaited(remoteNotebookChanges?.cancel());
    final cloud = widget.cloud;
    cloud?.addListener(retryRemoteWhenSynced);
    remoteNotebookChanges = cloud?.remoteNotebookChanges.listen((ids) {
      if (!ids.contains(widget.controller.notebook.id)) return;
      remoteDirty = true;
      unawaited(refreshRemote());
    });
  }

  Future<void> checkInitialDeletion() async {
    try {
      if (!await controller.repository.isDeleted(controller.notebook.id)) {
        return;
      }
    } catch (_) {
      return; // The normal sync listener can retry when the repository is ready.
    }
    if (!mounted || disposing) return;
    remoteDirty = true;
    await refreshRemote();
  }

  void retryRemoteWhenSynced() {
    if (remoteDirty && widget.cloud?.status.phase == SyncPhase.synced) {
      unawaited(refreshRemote());
    }
  }

  void localSettled() {
    reconcilePages();
    if (!widget.controller.saving) unawaited(refreshRemote());
  }

  List<NotebookPage>? observedPages;
  String? observedPageId;
  Rect? observedBounds;
  void rememberPageFocus() {
    observedPages = widget.controller.notebook.pages;
    observedPageId = page.id;
    observedBounds = layout.rect(pageIndex);
  }

  void reconcilePages() {
    final pages = widget.controller.notebook.pages;
    if (identical(pages, observedPages)) return;
    final retained =
        pageIndex < pages.length && pages[pageIndex].id == observedPageId
        ? pageIndex
        : pages.indexWhere((p) => p.id == observedPageId);
    final previousIndex = pageIndex;
    pageIndex = retained < 0 ? pageIndex.clamp(0, pages.length - 1) : retained;
    final bounds = layout.rect(pageIndex);
    if (retained < 0) {
      router.reset();
      selected = {};
      placingComment = false;
      pdfError = null;
      audioPlayer?.stop();
      if (viewSize != null) {
        view.ty = 24 - bounds.top * view.scale;
        if (!view.horizontalLocked) {
          view.tx = (viewSize!.width - layout.width * view.scale) / 2;
        }
      }
    } else if (viewSize != null && observedBounds != null) {
      // Keep the current sheet's origin when pages before it are inserted/removed.
      // Ordinary ink edits have identical bounds and leave the camera untouched.
      view.tx += (observedBounds!.left - bounds.left) * view.scale;
      view.ty += (observedBounds!.top - bounds.top) * view.scale;
    }
    if (previousIndex != pageIndex) pdfError = null;
    rememberPageFocus();
  }

  Future<void> refreshRemote() async {
    if (!remoteDirty || refreshingRemote || !canReceiveRemote) return;
    refreshingRemote = true;
    remoteDirty = false;
    final previousPage = page.id;
    try {
      final applied = await widget.controller.refreshRemote(
        canApply: () => canReceiveRemote,
      );
      if (!canReceiveRemote) remoteDirty = true;
      if (applied && mounted) {
        setState(() {
          final index = widget.controller.notebook.pages.indexWhere(
            (p) => p.id == previousPage,
          );
          if (index >= 0) pageIndex = index;
          rememberPageFocus();
          selected = {};
        });
      }
    } catch (_) {
      remoteDirty = true;
      return; // A later sync can retry without spinning on the same failure.
    } finally {
      refreshingRemote = false;
    }
    if (remoteDirty && canReceiveRemote) unawaited(refreshRemote());
  }

  late final CommentAudioPlayer? audioPlayer =
      widget.audio != null &&
          widget.assets != null &&
          widget.audioDirectory != null
      ? CommentAudioPlayer(
          device: widget.audio!,
          assets: widget.assets!,
          directory: widget.audioDirectory!,
        )
      : null;
  Object? pdfError;
  int pdfRenderVersion = 0;
  String? neighborKey;
  final neighborTokens = <PdfRenderCancellation>[];
  int pageIndex = 0;
  EditorTool tool = EditorTool.pen, gestureTool = EditorTool.pen;
  int penColor = 0xff202020, markerColor = 0xffe9ba3b;
  double penWidth = 1.5, markerWidth = 14;
  int get argb => tool == EditorTool.highlighter ? markerColor : penColor;
  set argb(int value) {
    if (tool == EditorTool.highlighter) {
      markerColor = value;
    } else {
      penColor = value;
    }
  }

  double get width => tool == EditorTool.highlighter ? markerWidth : penWidth;
  set width(double value) {
    if (tool == EditorTool.highlighter) {
      markerWidth = value;
    } else {
      penWidth = value;
    }
  }

  List<NotebookPage>? layoutPages;
  PageLayout? cachedLayout;
  PageLayout get layout {
    final pages = widget.controller.notebook.pages;
    if (!identical(pages, layoutPages)) {
      layoutPages = pages;
      cachedLayout = PageLayout(pages);
    }
    return cachedLayout!;
  }

  final editorFocus = FocusNode(debugLabel: 'Notebook editor');
  final view = paper.Viewport();
  final zoomFitChanges = ValueNotifier(0);
  Size? viewSize, paneSize;
  String? fittedPage;
  final draft = DraftInk();
  double pressureSensitivity = 1, stabilization = 0;
  PenSettings settings = const PenSettings();
  EditorTool? buttonPreviousTool;
  final buttonBridge = StylusButtonBridge();
  bool get acceptShortcut =>
      mounted &&
      widget.active &&
      inputActive &&
      !disposing &&
      !closing &&
      !reading &&
      !commentOpen &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    inputActive = state == AppLifecycleState.resumed;
    if (!inputActive) router.reset();
  }

  void resetShortcut() {
    cancelPageMenuHold();
    cancelSelectionDrag();
    _clearPageNavigation();
    if (settings.buttonMode == PenButtonMode.hold &&
        buttonPreviousTool != null) {
      tool = buttonPreviousTool!;
      buttonPreviousTool = null;
      if (mounted && !disposing) setState(() {});
    }
  }

  void stylusButton(bool pressed) {
    if (!acceptShortcut || settings.shortcutTool == null) return;
    EditorTool? next;
    if (settings.buttonMode == PenButtonMode.hold) {
      if (pressed) {
        buttonPreviousTool = tool;
        next = settings.shortcutTool;
      } else {
        next = buttonPreviousTool;
        buttonPreviousTool = null;
      }
    } else if (pressed) {
      if (buttonPreviousTool == null) {
        buttonPreviousTool = tool;
        next = settings.shortcutTool;
      } else {
        next = buttonPreviousTool;
        buttonPreviousTool = null;
      }
    }
    if (next == null || next == tool) return;
    cancelPageMenuHold();
    cancelSelectionDrag();
    final keepSelection =
        tool == EditorTool.selection || next == EditorTool.selection;
    router.changeInkTool(() {
      setState(() {
        tool = next!;
        if (!keepSelection) selected = {};
        placingComment = false;
      });
    });
  }

  final erased = <String>{};
  Set<String> selected = {};
  Offset? start, latest;
  bool movingSelection = false;
  final documentViewportKey = GlobalKey();
  _SelectionDrag? selectionDrag;
  late final router = InputRouter(
    onBegin: begin,
    onToolBegin: (event) => begin(event, toolChange: true),
    onUpdate: update,
    onEnd: end,
    onCancel: cancel,
    onNavigate: navigate,
    onStylusButton: stylusButton,
    onReset: resetShortcut,
  );
  NotebookPage get page =>
      widget.controller.notebook.pages[pageIndex.clamp(
        0,
        widget.controller.notebook.pages.length - 1,
      )];
  bool pageReady(NotebookPage source) =>
      source is! DeferredNotebookPage || source.isReady;

  final preparingPages = <DeferredNotebookPage>{};
  final failedPages = <DeferredNotebookPage>{};

  void preparePage(NotebookPage source) {
    if (source is! DeferredNotebookPage ||
        source.isReady ||
        failedPages.contains(source) ||
        !preparingPages.add(source)) {
      return;
    }
    // Let the current canvas paint and accept input before decoding a neighbor.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || disposing) return;
      try {
        await source.prepare();
      } catch (_) {
        failedPages.add(source);
      } finally {
        preparingPages.remove(source);
        if (mounted && !disposing) setState(() {});
      }
    });
  }

  NotebookPage thumbnailPage(NotebookPage source) => pageReady(source)
      ? source
      : NotebookPage(
          id: source.id,
          width: source.width,
          height: source.height,
          background: source.background.pattern == null
              ? const PageBackground.paper(PaperPattern.blank)
              : source.background,
        );

  InkPoint inkPoint(InputSample event) {
    final p = view.pagePoint(event.position), bounds = layout.rect(pageIndex);
    return InkPoint(
      x: p.x - bounds.left,
      y: p.y - bounds.top,
      pressure: event.pressure,
    );
  }

  Offset offset(InputSample event) {
    final p = inkPoint(event);
    return Offset(p.x, p.y);
  }

  InputSample sample(PointerEvent event) {
    final range = event.pressureMax - event.pressureMin;
    return InputSample(
      pointerId: event.pointer,
      device: event.kind == PointerDeviceKind.touch
          ? InputDevice.touch
          : event.kind == PointerDeviceKind.mouse
          ? InputDevice.mouse
          : InputDevice.pen,
      position: math.Point(event.localPosition.dx, event.localPosition.dy),
      pressure: (range > 0 ? (event.pressure - event.pressureMin) / range : 1.0)
          .clamp(0, 1),
      buttons: event.buttons,
    );
  }

  Rect get liveRasterBounds {
    final sheet = Rect.fromLTWH(0, 0, page.width, page.height);
    final size = viewSize;
    if (size == null) return sheet;
    final origin = layout.rect(pageIndex).topLeft;
    final visible = Rect.fromLTRB(
      -view.tx / view.scale - origin.dx,
      -view.ty / view.scale - origin.dy,
      (size.width - view.tx) / view.scale - origin.dx,
      (size.height - view.ty) / view.scale - origin.dy,
    );
    return visible.inflate(4 / view.scale).intersect(sheet);
  }

  void begin(InputSample event, {bool toolChange = false}) {
    if (reading) return;
    final p = inkPoint(event);
    gestureTool = tool;
    holdAnchor = null;
    gestureRecordingId = notebookAudio?.activeRecordingId;
    gestureAudioOffset = gestureRecordingId == null
        ? null
        : notebookAudio?.positionMs;
    start = latest = Offset(p.x, p.y);
    if (p.x < 0 || p.y < 0 || p.x > page.width || p.y > page.height) {
      start = latest = null;
      return;
    }
    if (tool == EditorTool.pen || tool == EditorTool.highlighter) {
      if (selected.isNotEmpty) setState(() {});
      if (tool == EditorTool.pen && shape != null) {
        shapePreview.value = ShapeTools.stroke(
          shape!,
          start!,
          start!,
          id: 'preview',
          argb: argb,
          width: width,
        );
        return;
      }
      draft.begin(
        p,
        tool: tool == EditorTool.highlighter
            ? InkTool.highlighter
            : InkTool.pen,
        argb: argb,
        width: width,
        sensitivity: pressureSensitivity,
        stabilization: stabilization,
        rasterBounds: liveRasterBounds,
        rasterScale: view.scale * MediaQuery.devicePixelRatioOf(context),
        pressureCurve: event.device == InputDevice.mouse
            ? PressureCurve.uniform
            : PressureCurve.expressive,
      );
      // The live painter is already mounted for ordinary writing.
      return;
    }
    // A synthetic handoff is not deliberate eraser contact. Movement or a
    // new physical contact can still erase the preceding segment normally.
    if (tool == EditorTool.eraser && !toolChange) eraseAt(p);
    if (tool == EditorTool.selection) {
      movingSelection =
          SelectionOperations.bounds(
            page,
            selected,
          )?.inflate(4).contains(start!) ??
          false;
      if (!movingSelection) selected = {};
    }
    setState(() {});
  }

  void update(InputSample event) {
    if (start == null) return;
    final p = inkPoint(event);
    final previous = latest;
    latest = Offset(p.x, p.y);
    if (gestureTool == EditorTool.pen ||
        gestureTool == EditorTool.highlighter) {
      if (gestureTool == EditorTool.pen && shape != null) {
        shapePreview.value = ShapeTools.stroke(
          shape!,
          start!,
          latest!,
          id: 'preview',
          argb: argb,
          width: width,
        );
        return;
      }
      final moved =
          holdAnchor == null ||
          (latest! - holdAnchor!).distance > 2 / view.scale;
      if (shapePreview.value != null && !moved) return;
      shapePreview.value = null;
      draft.add(p);
      if (moved) {
        holdAnchor = latest;
        holdTimer?.cancel();
      }
      if (moved && gestureTool == EditorTool.pen) {
        holdTimer = Timer(const Duration(milliseconds: 650), () {
          if (!mounted || disposing || draft.isEmpty || start == null) return;
          shapePreview.value = ShapeTools.recognize(
            InkStroke(
              id: 'preview',
              tool: InkTool.pen,
              argb: penColor,
              width: penWidth,
              points: List.of(draft.points),
            ),
          );
        });
      }
      return;
    }
    if (gestureTool == EditorTool.eraser) {
      if (previous == latest) return;
      final count = erased.length;
      eraseAt(p, from: previous);
      if (erased.length == count) return;
    }
    setState(() {});
  }

  void eraseAt(InkPoint p, {Offset? from}) {
    for (final s in page.strokes) {
      if (!erased.contains(s.id) &&
          StrokeGeometry.hitSweep(
            s,
            math.Point(from?.dx ?? p.x, from?.dy ?? p.y),
            math.Point(p.x, p.y),
            10 / view.scale,
          )) {
        erased.add(s.id);
      }
    }
  }

  void editPage(NotebookPage Function(NotebookPage) edit) {
    if (!pageReady(page)) return;
    final id = page.id;
    widget.controller.apply(
      (book) => book.copyWith(
        pages: book.pages.map((p) => p.id == id ? edit(p) : p).toList(),
      ),
    );
  }

  void end(InputSample event) {
    if (start == null) {
      cancel();
      return;
    }
    holdTimer?.cancel();
    final strokeId = const Uuid().v4();
    final point = inkPoint(event);
    var stroke =
        shapePreview.value?.copyWith(id: strokeId) ??
        draft.finish(strokeId, endpoint: point);
    if (stroke != null && gestureRecordingId != null) {
      stroke = stroke.copyWith(
        audioRecordingId: gestureRecordingId,
        audioOffsetMs: gestureAudioOffset,
      );
    }
    if (stroke != null) {
      final saved = stroke;
      editPage((p) => p.copyWith(strokes: [...p.strokes, saved]));
    } else if (gestureTool == EditorTool.eraser && erased.isNotEmpty) {
      final ids = Set<String>.of(erased);
      editPage(
        (p) => p.copyWith(
          strokes: p.strokes.where((s) => !ids.contains(s.id)).toList(),
        ),
      );
    } else if (gestureTool == EditorTool.selection && latest != null) {
      if (movingSelection) {
        final delta = latest! - start!;
        if (delta.distance > .01) {
          editPage((p) => SelectionOperations.translate(p, selected, delta));
        }
      } else {
        final rect = Rect.fromPoints(start!, latest!);
        selected = SelectionOperations.within(page, rect.inflate(1));
      }
    }
    cancel();
  }

  void cancel() {
    holdTimer?.cancel();
    holdAnchor = null;
    shapePreview.value = null;
    gestureRecordingId = null;
    gestureAudioOffset = null;
    if (mounted && !disposing) {
      setState(() {
        draft.cancel();
        erased.clear();
        start = latest = null;
        movingSelection = false;
      });
      unawaited(refreshRemote());
    }
  }

  void chooseTool(EditorTool selectedTool, {ShapeKind? shape}) {
    if (reading) return;
    router.reset();
    setState(() {
      buttonPreviousTool = null;
      tool = selectedTool;
      this.shape = shape;
      selected = {};
    });
  }

  void readPenSettings() {
    settings = widget.penPreferences?.value ?? const PenSettings();
    pressureSensitivity = settings.pressure;
    stabilization = settings.stabilization;
    router.preserveButtonOnReset = settings.buttonMode == PenButtonMode.toggle;
  }

  void penSettingsChanged() {
    if (disposing) return;
    router.reset();
    setState(() {
      if (buttonPreviousTool != null) tool = buttonPreviousTool!;
      buttonPreviousTool = null;
      readPenSettings();
    });
  }

  void changeInkColor(int color) {
    router.reset();
    if (selected.isNotEmpty) {
      editPage((p) => SelectionOperations.recolor(p, selected, color));
    }
    setState(() => argb = color);
  }

  void copySelection({bool cut = false, bool publishImage = true}) {
    if (reading || selected.isEmpty) return;
    router.reset();
    clipboard.capture(
      page,
      selected,
      recordings: widget.controller.notebook.recordings,
      forCut: cut,
    );
    if (cut) deleteSelection();
    setState(() {});
    if (!cut && publishImage && canPasteImage && selected.length == 1) {
      final image = selectedObject;
      final capturedAt = clipboard.capturedAt;
      if (image?.kind == PageObjectKind.image && capturedAt != null) {
        unawaited(copyImage(image!.assetId!, capturedAt));
      }
    }
  }

  Future<void> copyImage(String assetId, int capturedAt) async {
    try {
      await SystemImageClipboard.write(
        assets!.read(assetId),
        internalCopyTime: capturedAt,
      );
    } catch (_) {
      message('No se pudo copiar la imagen al portapapeles de Android.');
    }
  }

  Offset get insertionPoint {
    final size = viewSize;
    if (size == null) return const Offset(48, 48);
    final p = view.pagePoint(math.Point(size.width / 2, size.height / 2));
    final bounds = layout.rect(pageIndex);
    return Offset(
      (p.x - bounds.left).clamp(24, math.max(24, page.width - 120)),
      (p.y - bounds.top).clamp(24, math.max(24, page.height - 80)),
    );
  }

  void pasteSelection({Offset? at, String? pageId}) {
    if (reading || clipboard.isEmpty || controller.deletedRemotely) return;
    final target = pageId == null
        ? page
        : controller.notebook.pages.where((p) => p.id == pageId).firstOrNull;
    if (target == null || !pageReady(target)) return;
    if (target.id == page.id) router.reset();
    final previous = {
      ...target.strokes.map((s) => s.id),
      ...target.objects.map((o) => o.id),
    };
    final pasted = clipboard.paste(
      target,
      at ?? insertionPoint,
      newId: const Uuid().v4,
    );
    widget.controller.apply(
      (book) => book.copyWith(
        pages: book.pages.map((p) => p.id == target.id ? pasted : p).toList(),
        recordings: [
          ...book.recordings,
          ...clipboard.recordings.where(
            (r) => !book.recordings.any((existing) => existing.id == r.id),
          ),
        ],
      ),
    );
    if (page.id != target.id) return;
    setState(() {
      tool = EditorTool.selection;
      shape = null;
      selected = {
        ...pasted.strokes.map((s) => s.id),
        ...pasted.objects.map((o) => o.id),
      }.difference(previous);
    });
  }

  void duplicateSelection() {
    final bounds = SelectionOperations.bounds(page, selected);
    if (bounds == null) return;
    copySelection(publishImage: false);
    pasteSelection(at: bounds.topLeft + const Offset(16, 16));
  }

  Offset selectionPointer(Offset global) {
    final viewport =
        documentViewportKey.currentContext!.findRenderObject()! as RenderBox;
    final local = viewport.globalToLocal(global);
    final point = view.pagePoint(math.Point(local.dx, local.dy));
    return Offset(point.x, point.y) - layout.rect(pageIndex).topLeft;
  }

  void beginSelectionDrag(int handle, PointerDownEvent event) {
    if (reading ||
        commentOpen ||
        closing ||
        controller.deletedRemotely ||
        !pageReady(page) ||
        router.isWriting ||
        selectionDrag != null ||
        _pageNavigationDrag != null ||
        event.buttons != kPrimaryButton) {
      return;
    }
    final ids = SelectionOperations.editableIds(page, selected);
    final frame = SelectionFrame.of(page, ids);
    if (frame == null) return;
    if (widget.active) {
      editorFocus.requestFocus();
    } else {
      widget.onFocus?.call();
      startButtonBridge();
    }
    router.reset();
    setState(() {
      selectionDrag = _SelectionDrag(
        pageId: page.id,
        ids: ids,
        frame: frame,
        pointer: event.pointer,
        handle: handle,
        at: selectionPointer(event.position),
      );
    });
  }

  void updateSelectionDrag(PointerMoveEvent event) {
    final drag = selectionDrag;
    if (drag == null || drag.pointer != event.pointer) return;
    setState(() => drag.update(selectionPointer(event.position)));
  }

  void endSelectionDrag(PointerUpEvent event) {
    final drag = selectionDrag;
    if (drag == null || drag.pointer != event.pointer) return;
    drag.update(selectionPointer(event.position));
    setState(() => selectionDrag = null);
    if (drag.changed &&
        !reading &&
        page.id == drag.pageId &&
        !controller.deletedRemotely) {
      editPage(drag.apply);
    }
    unawaited(refreshRemote());
  }

  void cancelSelectionDrag() {
    if (selectionDrag == null) return;
    selectionDrag = null;
    if (mounted && !disposing) setState(() {});
  }

  Future<void> insertText({PageObject? existing}) async {
    if (reading || existing?.locked == true) return;
    router.reset();
    final targetId = page.id;
    final result = await showDialog<TextObjectDraft>(
      context: context,
      builder: (_) => TextObjectDialog(
        text: existing?.text ?? '',
        fontSize: existing?.fontSize ?? 16,
      ),
    );
    if (result == null || !mounted) return;
    final target = widget.controller.notebook.pages
        .where((p) => p.id == targetId)
        .firstOrNull;
    if (target == null) return;
    final margin = math.min(24.0, math.min(target.width, target.height) / 10);
    final availableWidth = math.min(
      existing?.width ?? 320,
      target.width - margin * 2,
    );
    final measure = TextPainter(
      text: TextSpan(
        text: result.text,
        style: TextStyle(fontSize: result.fontSize, fontFamily: 'Manrope'),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: availableWidth.toDouble());
    final height = math.min(
      target.height - margin * 2,
      math.max(result.fontSize * 1.4, measure.height + 8),
    );
    measure.dispose();
    final point = insertionPoint;
    final object =
        existing?.copyWith(
          text: result.text,
          fontSize: result.fontSize,
          height: height,
        ) ??
        PageObject(
          id: const Uuid().v4(),
          kind: PageObjectKind.text,
          x: point.dx.clamp(
            margin,
            math.max(margin, target.width - availableWidth - margin),
          ),
          y: point.dy.clamp(
            margin,
            math.max(margin, target.height - height - margin),
          ),
          width: availableWidth.toDouble(),
          height: height,
          text: result.text,
          fontSize: result.fontSize,
          argb: penColor,
        );
    await applyObject(targetId, object, create: existing == null);
  }

  void editSelectedText() {
    final object = selectedObject;
    if (selected.length == 1 && object?.kind == PageObjectKind.text) {
      unawaited(insertText(existing: object));
    }
  }

  PageObject? get selectedObject => page.objects
      .where((o) => selected.contains(o.id) && !o.locked)
      .firstOrNull;

  Future<void> applyObject(
    String pageId,
    PageObject object, {
    bool create = false,
  }) async {
    final target = controller.notebook.pages
        .where((p) => p.id == pageId)
        .firstOrNull;
    if (target == null ||
        (!create &&
            !target.objects.any((o) => o.id == object.id && !o.locked))) {
      return;
    }
    await controller.apply(
      (book) => book.copyWith(
        pages: book.pages
            .map(
              (p) => p.id != pageId
                  ? p
                  : p.copyWith(
                      objects: [
                        for (final current in p.objects)
                          if (current.id == object.id) object else current,
                        if (create) object,
                      ],
                    ),
            )
            .toList(),
      ),
    );
    if (mounted && page.id == pageId) {
      setState(() {
        tool = EditorTool.selection;
        shape = null;
        selected = {object.id};
      });
    }
  }

  Future<void> editImage() async {
    final object = selectedObject;
    if (reading || assets == null || object?.kind != PageObjectKind.image) {
      message('Seleccioná una imagen para editarla.');
      return;
    }
    router.reset();
    final target = page.id;
    try {
      final edited = await showImageEditor(
        context,
        assets: assets!,
        object: object!,
      );
      if (mounted && edited != null) {
        final targetPage = controller.notebook.pages
            .where((p) => p.id == target)
            .firstOrNull;
        if (targetPage == null) return;
        final scale = math.min(
          1.0,
          math.min(
            targetPage.width / edited.width,
            targetPage.height / edited.height,
          ),
        );
        final w = edited.width * scale, h = edited.height * scale;
        await applyObject(
          target,
          edited.copyWith(
            width: w,
            height: h,
            x: edited.x.clamp(0, math.max(0, targetPage.width - w)),
            y: edited.y.clamp(0, math.max(0, targetPage.height - h)),
          ),
        );
      }
    } catch (_) {
      message('No se pudo editar esa imagen.');
    }
  }

  Future<void> insertLatex() async {
    if (reading || assets == null) return;
    router.reset();
    final target = page;
    try {
      final result = await showLatexEditor(
        context,
        assets: assets!,
        position: insertionPoint,
        maxWidth: math.max(1.0, target.width - 48),
        maxHeight: math.max(1.0, target.height - 48),
        argb: penColor,
      );
      if (!mounted || result == null) return;
      final placed = result.copyWith(
        x: result.x.clamp(0, math.max(0, target.width - result.width)),
        y: result.y.clamp(0, math.max(0, target.height - result.height)),
      );
      await applyObject(target.id, placed, create: true);
    } catch (_) {
      message('No se pudo guardar la fórmula.');
    }
  }

  Future<void> insertElement() async {
    if (reading || root == null) return;
    router.reset();
    final targetId = page.id;
    final store = ElementStore(root: root!);
    try {
      final element = await showElementPicker(context, store: store);
      if (!mounted || element == null) return;
      final target = controller.notebook.pages
          .where((p) => p.id == targetId)
          .firstOrNull;
      if (target == null) return;
      final result = store.insert(
        element,
        target,
        insertionPoint,
        newId: const Uuid().v4,
      );
      final oldIds = {
        ...target.strokes.map((s) => s.id),
        ...target.objects.map((o) => o.id),
      };
      await controller.apply(
        (book) => book.copyWith(
          pages: book.pages.map((p) => p.id == targetId ? result : p).toList(),
        ),
      );
      if (mounted) {
        setState(() {
          tool = EditorTool.selection;
          shape = null;
          selected = {
            ...result.strokes.map((s) => s.id),
            ...result.objects.map((o) => o.id),
          }.difference(oldIds);
        });
      }
    } catch (e) {
      message(
        e is FormatException ? e.message : 'No se pudo insertar el elemento.',
      );
    }
  }

  Future<void> insertLink() async {
    if (reading) return;
    router.reset();
    final target = page;
    try {
      final choice = await showPageLinkPicker(
        context,
        repository: controller.repository,
      );
      if (!mounted || choice == null) return;
      final point = insertionPoint;
      final w = math.min(320.0, math.max(1.0, target.width - 48));
      final object = PageObject(
        id: const Uuid().v4(),
        kind: PageObjectKind.text,
        x: point.dx.clamp(0, math.max(0, target.width - w)),
        y: point.dy.clamp(0, math.max(0, target.height - 56)),
        width: w,
        height: 56,
        text: choice.label,
        link: choice.link,
      );
      await applyObject(target.id, object, create: true);
    } catch (_) {
      message('No se pudieron cargar los apuntes para enlazar.');
    }
  }

  void openPageLink(PageLink link) {
    router.reset();
    if (widget.onOpenLink != null) {
      widget.onOpenLink!(link);
      return;
    }
    if (link.notebookId == controller.notebook.id) {
      final index = controller.notebook.pages.indexWhere(
        (p) => p.id == link.pageId,
      );
      if (index >= 0) {
        changePage(index);
        return;
      }
    }
    message('El apunte o la página de destino no está disponible.');
  }

  void lockSelection() {
    if (reading || selected.isEmpty) return;
    router.reset();
    final ids = Set.of(selected);
    editPage(
      (p) => p.copyWith(
        objects: p.objects
            .map((o) => ids.contains(o.id) ? o.copyWith(locked: true) : o)
            .toList(),
      ),
    );
    setState(() => selected = {});
  }

  void unlockObjects() {
    if (reading) return;
    router.reset();
    editPage(
      (p) => p.copyWith(
        objects: p.objects
            .map((o) => o.locked ? o.copyWith(locked: false) : o)
            .toList(),
      ),
    );
    message('Objetos de esta hoja desbloqueados.');
  }

  List<Widget> workflowActions(void Function(VoidCallback) run) {
    Widget action(String label, IconData icon, VoidCallback callback) =>
        SizedBox(
          width: 96,
          child: Tooltip(
            message: label,
            child: TextButton(
              onPressed: () => run(callback),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(width: 48, height: 48, child: Icon(icon)),
                  Text(label, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        );
    final object = selectedObject;
    return [
      if (object?.kind == PageObjectKind.image && assets != null)
        action('Editar imagen', Icons.crop, editImage),
      if (object != null)
        action('Bloquear objetos', Icons.lock_outline, lockSelection),
      if (page.objects.any((o) => o.locked))
        action('Desbloquear objetos', Icons.lock_open, unlockObjects),
    ];
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> insertImage() async {
    if (reading || assets == null) return;
    router.reset();
    final id = page.id;
    final point = insertionPoint;
    try {
      final imported = await importPageImage(assets!);
      if (imported != null) await placeImage(id, point, imported);
    } catch (error) {
      message(
        error is FormatException
            ? error.message
            : 'No se pudo insertar esa imagen.',
      );
    }
  }

  Future<void> pasteFromClipboard(Offset point) async {
    if (reading || pastingImage || !pageReady(page)) return;
    if (!canPasteImage) {
      pasteSelection(at: point);
      return;
    }
    router.reset();
    final id = page.id;
    pastingImage = true;
    try {
      final bytes = await SystemImageClipboard.read(
        internalCopyTime: clipboard.capturedAt,
      );
      if (!mounted || disposing || closing) return;
      if (bytes == null) {
        if (!clipboard.isEmpty) {
          pasteSelection(at: point, pageId: id);
        } else {
          message('No hay una imagen en el portapapeles.');
        }
        return;
      }
      final image = await storePageImage(assets!, bytes);
      await placeImage(id, point, image);
    } catch (error) {
      final detail = switch (error) {
        FormatException(:final message) => message,
        PlatformException(:final message) => message,
        _ => null,
      };
      message(detail ?? 'No se pudo pegar la imagen.');
    } finally {
      pastingImage = false;
    }
  }

  Future<void> placeImage(
    String pageId,
    Offset point,
    StoredPageImage image,
  ) async {
    if (!mounted ||
        disposing ||
        closing ||
        reading ||
        controller.deletedRemotely) {
      return;
    }
    final target = controller.notebook.pages
        .where((p) => p.id == pageId)
        .firstOrNull;
    if (target == null || !pageReady(target)) return;
    final margin = math.min(24.0, math.min(target.width, target.height) / 10);
    final factor = math.min(
      1.0,
      math.min(
        (target.width - margin * 2) / image.width,
        (target.height * .5) / image.height,
      ),
    );
    final width = image.width * factor, height = image.height * factor;
    final object = PageObject(
      id: const Uuid().v4(),
      kind: PageObjectKind.image,
      x: point.dx.clamp(
        margin,
        math.max(margin, target.width - width - margin),
      ),
      y: point.dy.clamp(
        margin,
        math.max(margin, target.height - height - margin),
      ),
      width: width,
      height: height,
      assetId: image.assetId,
    );
    await applyObject(pageId, object, create: true);
  }

  void chooseFavorite(PenFavorite favorite) {
    chooseTool(favorite.tool);
    setState(() {
      argb = favorite.argb;
      width = favorite.width;
    });
  }

  Future<void> saveFavorite() async {
    if (favorites == null || reading) return;
    router.reset();
    final text = TextEditingController();
    final favoriteTool = tool == EditorTool.highlighter
        ? EditorTool.highlighter
        : EditorTool.pen;
    final color = argb, strokeWidth = width;
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Guardar lápiz favorito'),
          content: TextField(
            controller: text,
            autofocus: true,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Nombre'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (text.text.trim().isNotEmpty) {
                  Navigator.pop(context, text.text.trim());
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      );
      if (name == null || !mounted) return;
      await favorites!.add(
        PenFavorite(
          id: const Uuid().v4(),
          name: name,
          tool: favoriteTool,
          argb: color,
          width: strokeWidth,
        ),
      );
      if (mounted) setState(() {});
    } catch (_) {
      message('No se pudo guardar el lápiz favorito.');
    } finally {
      text.dispose();
    }
  }

  Future<void> templates() async {
    if (reading || root == null || assets == null || widget.pdf == null) return;
    router.reset();
    final targetId = page.id;
    final template = await showTemplatePicker(
      context,
      store: TemplateStore(root: root!, assets: assets!, pdf: widget.pdf!),
    );
    if (template == null || !mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(template.name),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'apply'),
            child: const Text('Aplicar a esta hoja'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'add'),
            child: const Text('Agregar hoja con esta plantilla'),
          ),
          if (template.coverAssetId != null)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'cover'),
              child: const Text('Usar como portada'),
            ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    await widget.controller.apply((book) {
      if (action == 'cover') {
        return book.copyWith(coverAssetId: template.coverAssetId);
      }
      if (action == 'add') {
        final index = book.pages.indexWhere((p) => p.id == targetId);
        final pages = List<NotebookPage>.of(book.pages)
          ..insert(
            (index + 1).clamp(0, book.pages.length),
            NotebookPage(
              id: const Uuid().v4(),
              width: template.width,
              height: template.height,
              background: template.background,
            ),
          );
        return book.copyWith(pages: pages);
      }
      return book.copyWith(
        pages: book.pages
            .map(
              (p) => p.id == targetId
                  ? p.copyWith(background: template.background)
                  : p,
            )
            .toList(),
      );
    });
    if (mounted) {
      setState(() {
        pdfError = null;
        neighborKey = null;
        pdfRenderVersion++;
      });
    }
  }

  Future<void> searchNotebook() async {
    if (widget.pdf == null || assets == null) return;
    router.reset();
    final hit = await showDialog<SearchHit>(
      context: context,
      builder: (_) => NotebookSearchDialog(
        notebooks: [widget.controller.notebook],
        pdf: widget.pdf!,
        assets: assets!,
        onRecognized: (notebookId, pageId, fingerprint, text) async {
          final current = widget.controller.notebook.pages
              .where((p) => p.id == pageId)
              .firstOrNull;
          if (current == null ||
              await pageRecognitionFingerprint(current) != fingerprint) {
            return false;
          }
          final newest = widget.controller.notebook.pages
              .where((p) => p.id == pageId)
              .firstOrNull;
          if (newest == null ||
              await pageRecognitionFingerprint(newest) != fingerprint) {
            return false;
          }
          if (!identical(
            newest,
            widget.controller.notebook.pages
                .where((p) => p.id == pageId)
                .firstOrNull,
          )) {
            return false;
          }
          await widget.controller.apply(
            (book) => book.copyWith(
              pages: book.pages
                  .map(
                    (p) => p.id == pageId
                        ? p.copyWith(
                            recognizedText: text,
                            recognitionFingerprint: fingerprint,
                          )
                        : p,
                  )
                  .toList(),
            ),
          );
          return widget.controller.savingError == null;
        },
      ),
    );
    if (hit != null && mounted) changePage(hit.pageIndex);
  }

  Future<bool> suspendNotebookAudio() async {
    try {
      await notebookAudio?.suspend();
      return true;
    } catch (_) {
      if (mounted && !disposing) {
        setState(() {
          showRecording = true;
          showPages = false;
          showComments = false;
        });
        message(
          'El audio sigue pendiente de guardar. Reintentá o descartalo desde Audio de clase.',
        );
      }
      return false;
    }
  }

  Future<void> prepareClose() async {
    router.reset();
    if (!await suspendNotebookAudio()) {
      throw StateError('El audio está pendiente de guardar.');
    }
    await audioPlayer?.stop();
    await studyRequest;
  }

  void deleteSelection() {
    if (reading) return;
    if (selected.isEmpty) return;
    final ids = Set<String>.of(selected);
    editPage((p) => SelectionOperations.remove(p, ids));
    setState(() => selected = {});
  }

  void changePage(int index) {
    router.reset();
    audioPlayer?.stop();
    setState(() {
      placingComment = false;
      pageIndex = index;
      selected = {};
      if (viewSize != null) {
        final bounds = layout.rect(index);
        view.ty = 24 - bounds.top * view.scale;
        if (!view.horizontalLocked) {
          view.tx = (viewSize!.width - layout.width * view.scale) / 2;
        }
      }
      pdfError = null;
      rememberPageFocus();
    });
  }

  void toggleChatGpt() {
    FocusManager.instance.primaryFocus?.unfocus();
    router.reset();
    setState(() {
      showChatGpt = !showChatGpt;
      if (showChatGpt) openedChatGpt = true;
    });
  }

  bool dismissChatGpt() {
    if (!mounted || !showChatGpt) return false;
    toggleChatGpt();
    return true;
  }

  void chatFocusChanged() {
    if (mounted && !disposing) setState(() {});
  }

  void openStudyPage(String id) {
    if (!widget.active) return;
    final index = controller.notebook.pages.indexWhere((page) => page.id == id);
    if (index < 0) return;
    if (showChatGpt && !dockChatGpt) toggleChatGpt();
    changePage(index);
  }

  Future<void> editMarkdownPage() async {
    final source = page;
    final markdown = source.markdown;
    if (markdown == null || reading) return;
    final edited = await showDialog<String>(
      context: context,
      builder: (_) => _EditMarkdownDialog(markdown: markdown),
    );
    if (!mounted || edited == null || controller.deletedRemotely) return;
    final pages = controller.notebook.pages;
    final index = pages.indexWhere((sheet) => sheet.id == source.id);
    if (index < 0) return;
    final current = pages[index];
    if (current.markdown != markdown) {
      message('La hoja cambió. Volvé a abrir el editor Markdown.');
      return;
    }
    final sheets = updateMarkdownSheets(
      current,
      edited,
      newId: const Uuid().v4,
    );
    if (sheets.length == 1 &&
        sheets.single.markdown == current.markdown &&
        sheets.single.height == current.height) {
      return;
    }
    await controller.apply(
      (book) => book.copyWith(
        pages: [...pages.take(index), ...sheets, ...pages.skip(index + 1)],
      ),
    );
  }

  Future<void> managePage(int index) async {
    final original = controller.notebook.pages;
    if (reading || original.length < 2 || index >= original.length) return;
    final id = original[index].id;
    router.reset();
    final action = await showPageActions(
      context,
      index: index,
      pageCount: original.length,
    );
    if (!mounted || reading || controller.deletedRemotely || action == null) {
      return;
    }
    final pages = controller.notebook.pages.toList();
    final from = pages.indexWhere((sheet) => sheet.id == id);
    if (from < 0 || pages.length < 2) return;
    switch (action) {
      case MovePageAction(:final targetIndex):
        final target = targetIndex.clamp(0, pages.length - 1);
        if (from == target) return;
        final sheet = pages.removeAt(from);
        pages.insert(target, sheet);
      case DeletePageAction():
        pages.removeAt(from);
    }
    await controller.apply((book) => book.copyWith(pages: pages));
  }

  void addPage() {
    if (reading) return;
    router.reset();
    final after = pageIndex.clamp(
      0,
      widget.controller.notebook.pages.length - 1,
    );
    final pattern = page.background.pattern ?? PaperPattern.grid;
    widget.controller.apply(
      (book) => book.copyWith(
        pages: [
          ...book.pages.take(after + 1),
          NotebookPage(
            id: const Uuid().v4(),
            width: 595.28,
            height: 841.89,
            background: PageBackground.paper(pattern),
          ),
          ...book.pages.skip(after + 1),
        ],
      ),
    );
    changePage(after + 1);
  }

  void zoom(double factor) {
    if (viewSize != null &&
        !router.isWriting &&
        selectionDrag == null &&
        _pageNavigationDrag == null) {
      setState(
        () => view.zoom(
          factor,
          math.Point(viewSize!.width / 2, viewSize!.height / 2),
        ),
      );
    }
  }

  ({double min, double max}) _verticalViewportBounds(Size viewport) {
    // Allow room to move the first or last line away from the viewport edge.
    final margin = viewport.height / 3;
    return (
      min: math.min(
        -margin,
        viewport.height - layout.height * view.scale - margin,
      ),
      max: margin,
    );
  }

  void navigate(
    double dx,
    double dy,
    double factor,
    math.Point<double> anchor, {
    bool fromPageNavigation = false,
  }) {
    if (router.isWriting ||
        selectionDrag != null ||
        commentOpen ||
        (_pageNavigationDrag != null && !fromPageNavigation)) {
      return;
    }
    setState(() {
      view.zoom(factor, anchor);
      view.pan(dx, dy);
      if (viewSize != null) {
        final bounds = _verticalViewportBounds(viewSize!);
        view.ty = view.ty.clamp(bounds.min, bounds.max);
        final index = layout.nearest(
          (viewSize!.height / 2 - view.ty) / view.scale,
        );
        if (index != pageIndex) {
          pageIndex = index;
          selected = {};
          pdfError = null;
          audioPlayer?.stop();
        }
      }
      rememberPageFocus();
    });
  }

  static const _pageNavigationHitWidth = 48.0;
  static const _pageNavigationInset = 8.0;
  static const _minPageNavigationHeight = 48.0;
  ({int pointer, double startY, double startOffset, double ratio})?
  _pageNavigationDrag;

  bool _showPageNavigation(Size viewport) =>
      _isAndroid &&
      !reading &&
      viewport.height >
          _minPageNavigationHeight + 2 * _pageNavigationInset + 1 &&
      viewport.width >=
          _pageNavigationHitWidth +
              (_toolbarFloating
                  ? _minimumFloatingToolbarWidth
                  : _pageNavigationHitWidth) &&
      layout.height * view.scale > viewport.height + 1;

  void _startPageNavigation(PointerDownEvent event, double ratio) {
    if (event.buttons != kPrimaryButton ||
        _pageNavigationDrag != null ||
        router.isWriting ||
        selectionDrag != null ||
        commentOpen ||
        !inputActive ||
        closing ||
        controller.deletedRemotely) {
      return;
    }
    if (widget.active) {
      editorFocus.requestFocus();
    } else {
      widget.onFocus?.call();
      startButtonBridge();
    }
    router.reset();
    _pageNavigationDrag = (
      pointer: event.pointer,
      startY: event.position.dy,
      startOffset: view.ty,
      ratio: ratio,
    );
  }

  void _movePageNavigation(PointerEvent event) {
    final drag = _pageNavigationDrag;
    if (drag == null || drag.pointer != event.pointer) return;
    final target =
        drag.startOffset - (event.position.dy - drag.startY) * drag.ratio;
    if (target == view.ty) return;
    navigate(
      0,
      target - view.ty,
      1,
      const math.Point(0.0, 0.0),
      fromPageNavigation: true,
    );
  }

  void _finishPageNavigation(PointerEvent event) {
    if (_pageNavigationDrag?.pointer == event.pointer) {
      _clearPageNavigation();
    }
  }

  void _clearPageNavigation() {
    if (_pageNavigationDrag == null) return;
    _pageNavigationDrag = null;
    // Finish any page or tool change that reset the router before applying sync.
    scheduleMicrotask(() => unawaited(refreshRemote()));
  }

  Widget _pageNavigationThumb(BuildContext context, Size viewport) {
    final bounds = _verticalViewportBounds(viewport);
    final scrollRange = bounds.max - bounds.min;
    final trackHeight = viewport.height - 2 * _pageNavigationInset;
    final thumbHeight =
        (trackHeight * viewport.height / (viewport.height + scrollRange))
            .clamp(_minPageNavigationHeight, math.min(76.0, trackHeight - 1))
            .toDouble();
    final thumbTravel = trackHeight - thumbHeight;
    final fraction = ((bounds.max - view.ty) / scrollRange).clamp(0.0, 1.0);
    final colors = Theme.of(context).colorScheme;
    return Positioned(
      right: 0,
      top: _pageNavigationInset + fraction * thumbTravel,
      width: _pageNavigationHitWidth,
      height: thumbHeight,
      child: Semantics(
        label: 'Desplazamiento vertical',
        onScrollUp: () =>
            navigate(0, viewport.height * .8, 1, const math.Point(0.0, 0.0)),
        onScrollDown: () =>
            navigate(0, -viewport.height * .8, 1, const math.Point(0.0, 0.0)),
        child: Listener(
          key: const ValueKey('sheet-navigation-thumb'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) =>
              _startPageNavigation(event, scrollRange / thumbTravel),
          onPointerMove: _movePageNavigation,
          onPointerUp: (event) {
            _movePageNavigation(event);
            _finishPageNavigation(event);
          },
          onPointerCancel: _finishPageNavigation,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: 14,
                height: thumbHeight,
                decoration: BoxDecoration(
                  color: colors.inverseSurface.withValues(alpha: .78),
                  border: Border.all(
                    color: colors.onInverseSurface.withValues(alpha: .64),
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildDocument(BuildContext context, BoxConstraints constraints) {
    if (viewSize == null || fittedPage == null) {
      final previousScale = view.scale;
      view.fit(
        constraints.maxWidth,
        constraints.maxHeight,
        page.width,
        pageReady(page) && page.markdown != null
            ? math.min(page.height, markdownSheetHeight)
            : page.height,
      );
      final bounds = layout.rect(pageIndex);
      view.tx -= bounds.left * view.scale;
      view.ty -= bounds.top * view.scale;
      fittedPage = page.id;
      if (view.scale != previousScale) {
        // The canvas already uses the fitted viewport in this layout pass.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !disposing) zoomFitChanges.value++;
        });
      }
    }
    final currentPaneSize = MediaQuery.sizeOf(context);
    final chatDocked = showChatGpt && dockChatGpt;
    if (viewSize != null &&
        paneSize != null &&
        (paneSize != currentPaneSize || chatDocked != chatWasDocked)) {
      view.tx += (constraints.maxWidth - viewSize!.width) / 2;
      view.ty += (constraints.maxHeight - viewSize!.height) / 2;
    }
    chatWasDocked = chatDocked;
    paneSize = currentPaneSize;
    viewSize = constraints.biggest;
    final viewport = Rect.fromLTWH(
      -view.tx / view.scale,
      -view.ty / view.scale,
      constraints.maxWidth / view.scale,
      constraints.maxHeight / view.scale,
    );
    final visible = layout.visible(viewport);
    preparePage(page);
    for (final index in visible) {
      final source = controller.notebook.pages[index];
      if (index == pageIndex || pageReady(source)) continue;
      final bounds = layout.rect(index);
      final exposure = bounds.intersect(viewport);
      // A sliver at an edge does not justify decoding the whole sheet.
      if (exposure.height >= math.min(bounds.height, viewport.height) / 4 &&
          exposure.width >= math.min(bounds.width, viewport.width) / 4) {
        preparePage(source);
      }
    }
    final rasterScale = view.scale * MediaQuery.devicePixelRatioOf(context);
    final canvas = Listener(
      key: const ValueKey('document-viewport'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: pointerDown,
      onPointerMove: (e) {
        final press = pageMenuPress;
        if (press != null &&
            press.pointer == e.pointer &&
            (e.localPosition - press.origin).distance >
                (press.stylus ? 4.0 : kTouchSlop)) {
          cancelPageMenuHold();
        }
        if (linkPointer == e.pointer &&
            (e.localPosition - linkPressPosition!).distance > 8) {
          pressedLink = null;
        }
        router.move(sample(e));
      },
      onPointerUp: (e) {
        if (pageMenuPress?.pointer == e.pointer) cancelPageMenuHold();
        router.up(sample(e));
        if (linkPointer == e.pointer) {
          final link = pressedLink;
          pressedLink = null;
          linkPointer = null;
          if (reading &&
              link != null &&
              (e.localPosition - linkPressPosition!).distance <= 8) {
            openPageLink(link);
          }
        }
      },
      onPointerCancel: (e) {
        if (pageMenuPress?.pointer == e.pointer) cancelPageMenuHold();
        pressedLink = null;
        linkPointer = null;
        router.cancel(e.pointer);
      },
      onPointerHover: (e) => router.hover(sample(e)),
      onPointerPanZoomUpdate: (e) {
        navigate(
          e.panDelta.dx,
          e.panDelta.dy,
          e.scale / trackpadScale,
          math.Point(e.localPosition.dx, e.localPosition.dy),
        );
        trackpadScale = e.scale;
      },
      onPointerPanZoomStart: (_) {
        cancelPageMenuHold();
        trackpadScale = 1;
      },
      onPointerPanZoomEnd: (_) {
        trackpadScale = 1;
      },
      onPointerSignal: (e) {
        if (e is! PointerScrollEvent || router.isWriting) return;
        cancelPageMenuHold();
        final zooming = HardwareKeyboard.instance.isControlPressed;
        navigate(
          zooming ? 0 : -e.scrollDelta.dx,
          zooming ? 0 : -e.scrollDelta.dy,
          zooming ? math.exp(-e.scrollDelta.dy / 500) : 1,
          math.Point(e.localPosition.dx, e.localPosition.dy),
        );
      },
      child: ColoredBox(
        color: Theme.of(context).brightness == Brightness.dark
            ? Colors.black
            : const Color(0xffeeeeee),
        child: Stack(
          children: [
            for (final index in visible) buildPage(index, visible, rasterScale),
          ],
        ),
      ),
    );
    final frame =
        !reading && start == null && selected.isNotEmpty && pageReady(page)
        ? selectionDrag?.previewFrame ?? SelectionFrame.of(page, selected)
        : null;
    final pageOrigin = layout.rect(pageIndex).topLeft;
    final showPageNavigation = _showPageNavigation(constraints.biggest);
    return ClipRect(
      key: documentViewportKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          canvas,
          if (showPageNavigation)
            _pageNavigationThumb(context, constraints.biggest),
          if (frame != null)
            SelectionHandles(
              frame: SelectionFrame(
                center:
                    Offset(view.tx, view.ty) +
                    (frame.center + pageOrigin) * view.scale,
                size: frame.size * view.scale,
                rotation: frame.rotation,
              ),
              onDown: beginSelectionDrag,
              onMove: updateSelectionDrag,
              onUp: endSelectionDrag,
              onCancel: (event) {
                if (selectionDrag?.pointer != event.pointer) return;
                cancelSelectionDrag();
                unawaited(refreshRemote());
              },
            ),
          if (frame != null &&
              selectionDrag == null &&
              selected.length == 1 &&
              selectedObject?.kind == PageObjectKind.text)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(12),
                  child: TextButton.icon(
                    onPressed: editSelectedText,
                    icon: const Icon(Icons.edit_note),
                    label: const Text('Editar texto'),
                  ),
                ),
              ),
            ),
          if (_isAndroid && !reading && _toolbarFloating)
            _floatingToolbar(
              sheetReady: pageReady(page),
              trailingInset: showPageNavigation ? _pageNavigationHitWidth : 0,
            ),
        ],
      ),
    );
  }

  double trackpadScale = 1;

  Widget buildPage(int index, List<int> visible, double rasterScale) {
    final source = widget.controller.notebook.pages[index],
        bounds = layout.rect(index);
    final active = index == pageIndex;
    final ready = pageReady(source);
    final lasso =
        ready &&
            active &&
            gestureTool == EditorTool.selection &&
            !movingSelection &&
            start != null &&
            latest != null
        ? Rect.fromPoints(start!, latest!)
        : null;
    var display = source;
    if (ready && active && erased.isNotEmpty) {
      display = display.copyWith(
        strokes: display.strokes.where((s) => !erased.contains(s.id)).toList(),
      );
    }
    if (ready && active && movingSelection && start != null && latest != null) {
      final delta = latest! - start!;
      display = SelectionOperations.translate(display, selected, delta);
    }
    final drag = selectionDrag;
    if (ready &&
        active &&
        drag != null &&
        drag.pageId == source.id &&
        drag.changed) {
      display = drag.apply(display);
    }
    return Positioned(
      key: ValueKey('sheet-${source.id}'),
      left: view.tx + bounds.left * view.scale,
      top: view.ty + bounds.top * view.scale,
      width: source.width,
      height: source.height,
      child: Transform.scale(
        scale: view.scale,
        alignment: Alignment.topLeft,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Color(0x1c000000),
                  blurRadius: 18,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (ready)
                    PaperCanvas(
                      key: ValueKey('canvas-${source.id}'),
                      page: display,
                      assets: assets,
                      externalInput: true,
                      tool: tool,
                      onStroke: (_) {},
                      background: widget.pdf == null || !source.background.isPdf
                          ? null
                          : PdfPageBackground(
                              key: ValueKey('${source.id}-$pdfRenderVersion'),
                              pdf: widget.pdf!,
                              page: source,
                              scale: rasterScale,
                              onError: (error) {
                                if (mounted && source.id == page.id) {
                                  setState(() => pdfError = error);
                                }
                              },
                              onRendered: () =>
                                  preloadNeighbors(visible, rasterScale),
                            ),
                    ),
                  if (ready && active)
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: ShapePreviewPainter(shapePreview, ink: draft),
                      ),
                    ),
                  if (ready)
                    CustomPaint(
                      painter: CommentPinsPainter(source.comments, view.scale),
                    ),
                  if (ready && active && (movingSelection || lasso != null))
                    CustomPaint(
                      painter: _SelectionPainter(
                        display,
                        selected,
                        lasso,
                        view.scale,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> close() async {
    if (widget.workspaceManaged) {
      widget.onClose?.call();
      return;
    }
    if (closing) return;
    closing = true;
    try {
      await prepareClose();
      await widget.controller.flush();
      if (!mounted) return;
      setState(() => allowPop = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Tus últimos cambios todavía no se guardaron. Reintentá antes de salir.',
            ),
          ),
        );
      }
    } finally {
      closing = false;
    }
  }

  void placeComment() {
    if (reading || !pageReady(page)) return;
    router.reset();
    setState(() => placingComment = true);
  }

  Future<void> openComment(PageComment comment, {bool creating = false}) async {
    if (!await suspendNotebookAudio()) return;
    if (!mounted) return;
    if (commentOpen) return;
    router.reset();
    final pageId = page.id;
    commentOpen = true;
    try {
      await audioPlayer?.stop();
      if (!mounted) return;
      final result = await showDialog<PageComment>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CommentDialog(
          comment: comment,
          readOnly: reading,
          assets: widget.assets,
          audio: widget.audio,
          directory: widget.audioDirectory,
          player: audioPlayer,
        ),
      );
      if (result != null && mounted && !reading) {
        widget.controller.apply(
          (book) => book.copyWith(
            pages: book.pages
                .map(
                  (p) => p.id != pageId
                      ? p
                      : p.copyWith(
                          comments: creating
                              ? [...p.comments, result]
                              : p.comments
                                    .map((c) => c.id == result.id ? result : c)
                                    .toList(),
                        ),
                )
                .toList(),
          ),
        );
      }
    } finally {
      commentOpen = false;
      unawaited(refreshRemote());
    }
  }

  PageLink? pressedLink;
  Offset? linkPressPosition;
  int? linkPointer;
  Timer? pageMenuHold;
  ({int pointer, Offset origin, bool stylus})? pageMenuPress;

  void cancelPageMenuHold() {
    pageMenuHold?.cancel();
    pageMenuHold = null;
    pageMenuPress = null;
  }

  void startPageMenuHold(
    PointerDownEvent event,
    Offset point, {
    required bool stylus,
  }) {
    final pageId = page.id;
    final initialSelection = selected;
    pageMenuPress = (
      pointer: event.pointer,
      origin: event.localPosition,
      stylus: stylus,
    );
    pageMenuHold = Timer(kLongPressTimeout, () {
      cancelPageMenuHold();
      if (!acceptShortcut ||
          page.id != pageId ||
          (!stylus && router.isWriting)) {
        return;
      }
      // A stationary tip may have started a dot or a lasso. Cancel the
      // gesture and restore the selection before showing its actions.
      router.reset();
      if (!identical(selected, initialSelection)) {
        setState(() => selected = initialSelection);
      }
      unawaited(showSheetMenu(event.position, point));
    });
  }

  Future<void> showSheetMenu(Offset position, Offset point) async {
    final pageId = page.id;
    final hasSelection =
        selected.isNotEmpty &&
        SelectionOperations.editableIds(page, selected).isNotEmpty;
    final items = <PopupMenuEntry<_SheetMenuAction>>[
      if (hasSelection) ...[
        const PopupMenuItem(
          value: _SheetMenuAction.copy,
          child: Text('Copiar'),
        ),
        const PopupMenuItem(value: _SheetMenuAction.cut, child: Text('Cortar')),
        const PopupMenuItem(
          value: _SheetMenuAction.duplicate,
          child: Text('Duplicar'),
        ),
        const PopupMenuItem(
          value: _SheetMenuAction.delete,
          child: Text('Eliminar'),
        ),
      ] else if (canPasteImage || !clipboard.isEmpty)
        const PopupMenuItem(
          value: _SheetMenuAction.paste,
          child: Text('Pegar'),
        ),
    ];
    if (items.isEmpty) return;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final action = await showMenu(
      context: context,
      position: RelativeRect.fromSize(
        overlay.globalToLocal(position) & Size.zero,
        overlay.size,
      ),
      items: items,
    );
    if (!acceptShortcut || page.id != pageId || !pageReady(page)) return;
    switch (action) {
      case _SheetMenuAction.paste:
        await pasteFromClipboard(point);
      case _SheetMenuAction.copy:
        copySelection();
      case _SheetMenuAction.cut:
        copySelection(cut: true);
      case _SheetMenuAction.duplicate:
        duplicateSelection();
      case _SheetMenuAction.delete:
        deleteSelection();
      case null:
        break;
    }
  }

  void pointerDown(PointerDownEvent event) {
    if (selectionDrag != null || _pageNavigationDrag != null) return;
    final touch = event.kind == PointerDeviceKind.touch;
    final stylus = event.kind == PointerDeviceKind.stylus;
    // A palm arriving during pen contact does not replace the active gesture.
    if (!touch || pageMenuPress?.stylus != true) cancelPageMenuHold();
    if (commentOpen || controller.deletedRemotely) return;
    if (widget.active) editorFocus.requestFocus();
    if (!widget.active) {
      widget.onFocus?.call();
      startButtonBridge();
    }
    final documentPoint = view.pagePoint(
      math.Point(event.localPosition.dx, event.localPosition.dy),
    );
    final hit = layout.hit(Offset(documentPoint.x, documentPoint.y));
    if (!router.isWriting && hit != null && hit != pageIndex) {
      setState(() {
        pageIndex = hit;
        rememberPageFocus();
        selected = {};
        pdfError = null;
      });
    }
    if (!pageReady(page)) {
      final input = sample(event);
      if (reading ||
          input.device == InputDevice.touch ||
          (input.device == InputDevice.mouse &&
              event.buttons == kMiddleMouseButton)) {
        router.down(input);
      }
      return;
    }
    final bounds = layout.rect(pageIndex);
    final position = math.Point(
      documentPoint.x - bounds.left,
      documentPoint.y - bounds.top,
    );
    if (hit == null && placingComment) return;
    if (placingComment && !reading) {
      if (position.x < 0 ||
          position.y < 0 ||
          position.x > page.width ||
          position.y > page.height) {
        return;
      }
      setState(() => placingComment = false);
      openComment(
        PageComment(
          id: const Uuid().v4(),
          x: position.x,
          y: position.y,
          text: '',
          createdAt: DateTime.now().toUtc(),
        ),
        creating: true,
      );
      return;
    }
    if (reading &&
        hit != null &&
        !router.isWriting &&
        (event.buttons == 0 || event.buttons == kPrimaryButton)) {
      if (linkPointer != null) {
        pressedLink = null;
        linkPointer = null;
      } else {
        for (final o in page.objects.reversed) {
          final d = Offset(
            position.x - o.x - o.width / 2,
            position.y - o.y - o.height / 2,
          );
          final local = Offset(
            d.dx * math.cos(o.rotation) +
                d.dy * math.sin(o.rotation) +
                o.width / 2,
            -d.dx * math.sin(o.rotation) +
                d.dy * math.cos(o.rotation) +
                o.height / 2,
          );
          if (o.link != null &&
              Rect.fromLTWH(0, 0, o.width, o.height).contains(local)) {
            pressedLink = o.link;
            linkPressPosition = event.localPosition;
            linkPointer = event.pointer;
            break;
          }
        }
      }
    }
    if (!router.isWriting) {
      // Pins are drawn above ink, so their visible target takes precedence.
      for (final comment in page.comments.reversed) {
        if (math.sqrt(
              math.pow(position.x - comment.x, 2) +
                  math.pow(position.y - comment.y, 2),
            ) <=
            15 / view.scale) {
          pressedLink = null;
          linkPointer = null;
          openComment(comment);
          return;
        }
      }
      if (reading && notebookAudio != null) {
        for (final stroke in page.strokes.reversed) {
          if (stroke.audioRecordingId != null &&
              StrokeGeometry.bounds(stroke)
                  .inflate(6 / view.scale)
                  .contains(Offset(position.x, position.y))) {
            pressedLink = null;
            linkPointer = null;
            unawaited(audioPlayer?.stop());
            unawaited(notebookAudio!.playStroke(stroke));
            return;
          }
        }
      }
    }
    if (hit != null &&
        !reading &&
        !router.isWriting &&
        (stylus || !router.hasTouches) &&
        (touch || stylus) &&
        event.buttons == kPrimaryButton &&
        (canPasteImage || !clipboard.isEmpty || selected.isNotEmpty)) {
      startPageMenuHold(event, Offset(position.x, position.y), stylus: stylus);
    }
    router.down(sample(event));
  }

  void deleteComment(PageComment comment) {
    if (reading) return;
    audioPlayer?.stop();
    editPage(
      (p) => p.copyWith(
        comments: p.comments.where((c) => c.id != comment.id).toList(),
      ),
    );
  }

  Future<void> rename() async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(title: widget.controller.notebook.title),
    );
    if (title != null && title.trim().isNotEmpty && mounted) {
      widget.controller.apply((book) => book.copyWith(title: title.trim()));
    }
  }

  Future<bool> unlockPdf({String? assetId}) async {
    final id = assetId ?? page.background.assetId;
    if (id == null || widget.pdf == null) return false;
    var incorrect = false;
    while (true) {
      if (!mounted) return false;
      final password = await askPdfPassword(context, incorrect: incorrect);
      if (password == null || !mounted) return false;
      try {
        await widget.pdf!.unlock(id, password);
        if (mounted) {
          setState(() {
            pdfError = null;
            pdfRenderVersion++;
            neighborKey = null;
          });
        }
        return true;
      } on PdfPasswordException {
        incorrect = true;
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo abrir el PDF.')),
          );
        }
        return false;
      }
    }
  }

  void preloadNeighbors(List<int> visible, double rasterScale) {
    final pdf = widget.pdf;
    if (pdf == null || !mounted) return;
    if (showPages) setState(() {});
    final pages = widget.controller.notebook.pages;
    final scaleStep = PdfService.scaleStep(rasterScale);
    final key = '${page.id}:$scaleStep:${pages.length}';
    if (key == neighborKey) return;
    neighborKey = key;
    for (final token in neighborTokens) {
      token.cancel();
    }
    neighborTokens.clear();
    final rasterPixelsPerPoint = scaleStep / 4;
    for (final index in [pageIndex + 1, pageIndex - 1]) {
      if (index < 0 ||
          index >= pages.length ||
          visible.contains(index) ||
          !pageReady(pages[index]) ||
          !pages[index].background.isPdf) {
        continue;
      }
      final neighbor = pages[index];
      final background = neighbor.background;
      final estimatedBytes =
          neighbor.width *
          neighbor.height *
          math.pow(rasterPixelsPerPoint, 2) *
          4;
      // Leave the cache room for current pages and their zoom previews.
      if (estimatedBytes > pdf.cache.maxBytes ~/ 3 ||
          pdf.cachedBackground(
                background.assetId!,
                background.pageNumber!,
                scale: rasterScale,
              ) !=
              null) {
        continue;
      }
      final token = PdfRenderCancellation();
      neighborTokens.add(token);
      pdf
          .renderBackground(
            background.assetId!,
            background.pageNumber!,
            scale: rasterScale,
            cancellation: token,
          )
          .then<void>((_) {
            if (mounted && showPages && !token.isCancelled) setState(() {});
          }, onError: (Object _) {});
      break;
    }
  }

  Future<void> sharePdf() async {
    final service = widget.share;
    if (service == null || exporting || choosingShare) return;
    ShareTarget? target;
    if (service.targets.length == 1) {
      target = service.targets.single;
    } else {
      choosingShare = true;
      router.reset();
      try {
        target = await showModalBottomSheet<ShareTarget>(
          context: context,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Compartir PDF',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (service.targets.contains(ShareTarget.copyFile))
                    ListTile(
                      leading: const Icon(Icons.copy_outlined),
                      title: const Text('Copiar archivo PDF'),
                      subtitle: const Text(
                        'Pegalo en un chat o en otra aplicación.',
                      ),
                      onTap: () => Navigator.pop(context, ShareTarget.copyFile),
                    ),
                  if (service.targets.contains(ShareTarget.email))
                    ListTile(
                      leading: const Icon(Icons.mail_outline),
                      title: const Text('Compartir por correo'),
                      subtitle: const Text(
                        'Abrir un mensaje con el PDF adjunto.',
                      ),
                      onTap: () => Navigator.pop(context, ShareTarget.email),
                    ),
                ],
              ),
            ),
          ),
        );
      } finally {
        choosingShare = false;
      }
    }
    if (mounted && target != null) await deliverPdf(shareTarget: target);
  }

  Future<void> exportPdf() => deliverPdf();
  Future<void> deliverPdf({ShareTarget? shareTarget}) async {
    if (exporting ||
        widget.pdf == null ||
        (shareTarget == null ? widget.files == null : widget.share == null)) {
      return;
    }
    setState(() => exporting = true);
    try {
      final snapshot = widget.controller.notebook;
      await widget.controller.flush();
      Uint8List? bytes;
      if (identical(snapshot, exportedSnapshot)) bytes = exportedBytes;
      bytes ??= await PdfExportService(widget.pdf!).exportWithUnlock(
        snapshot,
        (assetId) =>
            mounted ? unlockPdf(assetId: assetId) : Future.value(false),
      );
      if (!mounted || bytes == null) return;
      // Cache one reasonably sized snapshot, never a growing set of PDFs.
      if (bytes.length <= 32 * 1024 * 1024) {
        exportedSnapshot = snapshot;
        exportedBytes = bytes;
      }
      if (shareTarget != null) {
        final accepted = await widget.share!.share(
          bytes,
          name: snapshot.title,
          target: shareTarget,
        );
        if (!accepted) throw StateError('No hay una aplicación disponible.');
        if (mounted && shareTarget == ShareTarget.copyFile) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('PDF copiado. Pegalo donde quieras compartirlo.'),
            ),
          );
        }
      } else {
        final saved = await widget.files!.savePdf(bytes, name: snapshot.title);
        if (mounted && saved) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('PDF guardado.')));
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              shareTarget == null
                  ? 'No se pudo exportar el PDF. Tus anotaciones siguen guardadas en Nala.'
                  : 'No se pudo compartir el PDF. Tus anotaciones siguen guardadas. Podés reintentar o guardar una copia.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => exporting = false);
        unawaited(refreshRemote());
      }
    }
  }

  @override
  void dispose() {
    disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    buttonBridge.dispose();
    widget.penPreferences?.removeListener(penSettingsChanged);
    holdTimer?.cancel();
    widget.cloud?.removeListener(retryRemoteWhenSynced);
    unawaited(remoteNotebookChanges?.cancel());
    widget.controller.removeListener(localSettled);
    for (final token in neighborTokens) {
      token.cancel();
    }
    router.reset();
    draft.dispose();
    shapePreview.dispose();
    zoomFitChanges.dispose();
    favorites?.dispose();
    _floatingToolbarPosition.dispose();
    toolbarPreferences?.removeListener(toolbarChanged);
    if (ownsToolbarPreferences) toolbarPreferences?.dispose();
    chatFocus.removeListener(chatFocusChanged);
    chatFocus.dispose();
    editorFocus.dispose();
    notebookAudio?.dispose();
    audioPlayer?.dispose();
    super.dispose();
  }

  Widget buildToolbar({
    bool fallback = false,
    bool floating = false,
    required bool sheetReady,
  }) => EditorToolbar(
    floating: floating,
    dragHandle: fallback ? null : _toolbarGrip(floating: floating),
    layout: fallback
        ? ToolbarLayout.defaults().copyWith(
            quickColors: toolbarLayout.quickColors,
            visible: {
              ToolbarAction.color,
              ToolbarAction.width,
              ToolbarAction.undo,
              ToolbarAction.redo,
            },
          )
        : toolbarLayout,
    onShortcut: {
      ToolbarAction.text: sheetReady ? () => insertText() : null,
      ToolbarAction.image: sheetReady && assets != null ? insertImage : null,
      ToolbarAction.latex: sheetReady && assets != null
          ? () => insertLatex()
          : null,
      ToolbarAction.link: sheetReady ? insertLink : null,
      ToolbarAction.elements: sheetReady && root != null ? insertElement : null,
      ToolbarAction.templates:
          !sheetReady || root == null || widget.pdf == null || assets == null
          ? null
          : templates,
      ToolbarAction.search: widget.pdf == null || assets == null
          ? null
          : searchNotebook,
      ToolbarAction.audio: notebookAudio == null
          ? null
          : () => setState(() => showRecording = !showRecording),
    },
    tool: tool,
    onTool: chooseTool,
    shape: shape,
    onShape: fallback
        ? null
        : (value) => chooseTool(EditorTool.pen, shape: value),
    onOpenMenu: router.reset,
    onMoreTools: fallback ? null : moreTools,
    argb: argb,
    onColor: changeInkColor,
    width: width,
    onWidth: (w) => setState(() => width = w),
    canUndo: controller.canUndo,
    canRedo: controller.canRedo,
    onUndo: () {
      router.reset();
      controller.undo();
    },
    onRedo: () {
      router.reset();
      controller.redo();
    },
  );

  Future<void> moreTools() async {
    router.reset();
    final sheetId = page.id;
    await showDialog<void>(
      context: context,
      builder: (panelContext) {
        void run(VoidCallback callback) {
          Navigator.pop(panelContext);
          router.reset();
          callback();
        }

        final ready = pageReady(page);
        final objectActions = !reading && ready
            ? workflowActions(run)
            : const <Widget>[];

        return Dialog(
          alignment: Alignment.topRight,
          insetPadding: const EdgeInsets.fromLTRB(16, 112, 16, 16),
          child: SizedBox(
            width: 440,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(panelContext).height * .65,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(
                      left: 20,
                      right: 8,
                      top: 8,
                      bottom: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Más herramientas',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cerrar herramientas',
                          onPressed: () => Navigator.pop(panelContext),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!reading) ...[
                            Wrap(
                              spacing: 8,
                              children: [
                                PopupMenuButton<EditorTool>(
                                  tooltip: 'Herramienta de escritura',
                                  onOpened: router.reset,
                                  onSelected: (value) =>
                                      run(() => chooseTool(value)),
                                  itemBuilder: (_) => [
                                    for (final t in EditorTool.values)
                                      PopupMenuItem(
                                        value: t,
                                        child: Text(
                                          toolbarLabels[ToolbarAction.values[t
                                              .index]]!,
                                        ),
                                      ),
                                  ],
                                  child: const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: Text('Herramienta de escritura'),
                                  ),
                                ),
                                Tooltip(
                                  message: 'Personalizar barra',
                                  child: TextButton.icon(
                                    onPressed: toolbarPreferences == null
                                        ? null
                                        : () => run(customizeToolbar),
                                    icon: const Icon(Icons.tune),
                                    label: const Text('Personalizar barra'),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(
                              height: 56,
                              child: buildToolbar(
                                fallback: true,
                                sheetReady: pageReady(page),
                              ),
                            ),
                            if (objectActions.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: objectActions,
                              ),
                            ],
                            const Divider(height: 24),
                          ],
                          AdvancedToolbar(
                            onOpenMenu: router.reset,
                            pattern: ready ? page.background.pattern : null,
                            onPattern: (pattern) => run(() {
                              final current = page.background.pattern;
                              if (page.id != sheetId ||
                                  current == null ||
                                  current == pattern) {
                                return;
                              }
                              editPage(
                                (p) => p.copyWith(
                                  background: PageBackground.paper(pattern),
                                ),
                              );
                            }),
                            onImage: !ready || assets == null
                                ? null
                                : () => run(insertImage),
                            chatIcon: hasChatGpt ? const ChatGptLogo() : null,
                            onChat: hasChatGpt
                                ? () => run(toggleChatGpt)
                                : null,
                            favorites: favoriteValues,
                            onFavorite: (value) =>
                                run(() => chooseFavorite(value)),
                            onSaveFavorite: favorites == null
                                ? null
                                : () => run(saveFavorite),
                            onRemoveFavorite: favorites == null
                                ? null
                                : (id) => run(() async {
                                    try {
                                      await favorites!.remove(id);
                                      if (mounted) setState(() {});
                                    } catch (_) {
                                      message('No se pudo quitar el favorito.');
                                    }
                                  }),
                            onTemplates:
                                !ready ||
                                    root == null ||
                                    assets == null ||
                                    widget.pdf == null
                                ? null
                                : () => run(templates),
                            onSearch: widget.pdf == null || assets == null
                                ? null
                                : () => run(searchNotebook),
                            onAudio: notebookAudio == null
                                ? null
                                : () => run(() async {
                                    await audioPlayer?.stop();
                                    if (!mounted) return;
                                    if (showRecording &&
                                        !await suspendNotebookAudio()) {
                                      return;
                                    }
                                    if (mounted) {
                                      setState(() {
                                        showRecording = !showRecording;
                                        if (showRecording) {
                                          showComments = false;
                                          showPages = false;
                                        }
                                      });
                                    }
                                  }),
                            reading: reading,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (mounted) router.reset();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      if (controller.deletedRemotely) {
        final session = notebookAudio;
        final closeDeleted = widget.onCloseDeleted ?? close;
        final deletedNotice = Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('El apunte se eliminó en otro dispositivo.'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: closeDeleted,
                child: const Text('Cerrar apunte'),
              ),
            ],
          ),
        );
        return PopScope(
          canPop: widget.workspaceManaged || allowPop,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !widget.workspaceManaged) close();
          },
          child: Scaffold(
            body: SafeArea(
              child: session == null
                  ? Center(child: deletedNotice)
                  : ListenableBuilder(
                      listenable: session,
                      child: deletedNotice,
                      builder: (context, notice) => Column(
                        children: [
                          Expanded(child: Center(child: notice)),
                          if (session.busy ||
                              session.recording ||
                              session.pendingSave)
                            Expanded(
                              child: RecordingPanel(
                                session: session,
                                controller: controller,
                                onClose: closeDeleted,
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ),
        );
      }
      final currentPage = page;
      final sheetReady = pageReady(currentPage);
      final fullscreen = FullscreenScope.of(context);
      final toolbarDocked = !reading && !_toolbarFloating;
      return CallbackShortcuts(
        bindings: widget.active && !chatFocus.hasFocus
            ? {
                const SingleActivator(
                  LogicalKeyboardKey.keyZ,
                  control: true,
                ): () {
                  if (reading) return;
                  router.reset();
                  controller.undo();
                },
                const SingleActivator(
                  LogicalKeyboardKey.keyZ,
                  control: true,
                  shift: true,
                ): () {
                  if (reading) return;
                  router.reset();
                  controller.redo();
                },
                const SingleActivator(LogicalKeyboardKey.keyP): () =>
                    chooseTool(EditorTool.pen),
                const SingleActivator(LogicalKeyboardKey.keyH): () =>
                    chooseTool(EditorTool.highlighter),
                const SingleActivator(LogicalKeyboardKey.keyE): () =>
                    chooseTool(EditorTool.eraser),
                const SingleActivator(LogicalKeyboardKey.keyS): () =>
                    chooseTool(EditorTool.selection),
                const SingleActivator(LogicalKeyboardKey.delete):
                    deleteSelection,
                const SingleActivator(
                  LogicalKeyboardKey.keyC,
                  control: true,
                ): () =>
                    copySelection(),
                const SingleActivator(
                  LogicalKeyboardKey.keyX,
                  control: true,
                ): () =>
                    copySelection(cut: true),
                const SingleActivator(LogicalKeyboardKey.keyV, control: true):
                    pasteSelection,
                const SingleActivator(LogicalKeyboardKey.keyD, control: true):
                    duplicateSelection,
              }
            : const {},
        child: Focus(
          focusNode: editorFocus,
          canRequestFocus: widget.active,
          autofocus: widget.active,
          child: PopScope(
            canPop: widget.workspaceManaged || (!showChatGpt && allowPop),
            onPopInvokedWithResult: (didPop, result) {
              if (didPop || widget.workspaceManaged) return;
              if (!dismissChatGpt()) close();
            },
            child: Scaffold(
              appBar: AppBar(
                leading: IconButton(
                  tooltip: 'Volver a mis apuntes',
                  onPressed: close,
                  icon: const Icon(Icons.arrow_back),
                ),
                toolbarHeight: 56,
                leadingWidth: 48,
                titleSpacing: 8,
                title: Tooltip(
                  message: [
                    controller.notebook.title,
                    controller.notebook.subject,
                  ].where((text) => text.isNotEmpty).join(' · '),
                  child: Text(
                    controller.notebook.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                actions: [
                  IconButton(
                    tooltip: reading ? 'Modo editor' : 'Modo lectura',
                    isSelected: reading,
                    onPressed: () {
                      router.reset();
                      setState(() {
                        reading = !reading;
                        placingComment = false;
                        router.readOnly = reading;
                        selected = {};
                      });
                    },
                    icon: Icon(
                      reading ? Icons.edit_outlined : Icons.menu_book_outlined,
                    ),
                  ),
                  if (reading)
                    IconButton(
                      tooltip: 'Más herramientas',
                      onPressed: moreTools,
                      icon: const Icon(Icons.apps_outlined),
                    ),
                  if (widget.pdf != null && widget.share != null)
                    IconButton(
                      tooltip: 'Compartir PDF',
                      onPressed: exporting || choosingShare ? null : sharePdf,
                      icon: const Icon(Icons.share_outlined),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'Opciones del cuaderno',
                    onOpened: router.reset,
                    onCanceled: router.reset,
                    onSelected: (value) {
                      router.reset();
                      switch (value) {
                        case 'rename':
                          rename();
                        case 'markdown':
                          editMarkdownPage();
                        case 'export':
                          exportPdf();
                        case 'open':
                          widget.onOpenNotebook?.call();
                        case 'split':
                          widget.onSplitView?.call();
                        case 'dockToolbar':
                          _dockToolbar();
                        case 'fullscreen':
                          if (fullscreen != null) {
                            toggleFullscreen(context, fullscreen);
                          }
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'rename',
                        enabled: !reading,
                        child: const Text('Renombrar cuaderno'),
                      ),
                      if (!reading &&
                          sheetReady &&
                          currentPage.markdown != null)
                        const PopupMenuItem(
                          value: 'markdown',
                          child: Text('Editar Markdown'),
                        ),
                      if (widget.pdf != null && widget.files != null)
                        PopupMenuItem(
                          value: 'export',
                          enabled: !exporting,
                          child: const Text('Exportar PDF'),
                        ),
                      if (widget.onOpenNotebook != null)
                        const PopupMenuItem(
                          value: 'open',
                          child: Text('Abrir otro apunte'),
                        ),
                      if (widget.onSplitView != null)
                        PopupMenuItem(
                          value: 'split',
                          child: Text(
                            widget.splitView
                                ? 'Una sola vista'
                                : 'Vista dividida',
                          ),
                        ),
                      if (!reading && _toolbarFloating)
                        const PopupMenuItem(
                          value: 'dockToolbar',
                          child: Text('Acoplar barra de herramientas'),
                        ),
                      if (fullscreen case final mode? when mode.available)
                        PopupMenuItem(
                          value: 'fullscreen',
                          enabled: !mode.changing,
                          child: Text(
                            mode.enabled
                                ? 'Salir de pantalla completa'
                                : 'Pantalla completa',
                          ),
                        ),
                    ],
                  ),
                  IconButton(
                    tooltip: 'Páginas',
                    isSelected: showPages,
                    onPressed: () {
                      router.reset();
                      setState(() => showPages = !showPages);
                    },
                    icon: const Icon(Icons.view_sidebar_outlined),
                  ),
                  IconButton(
                    tooltip: 'Comentarios',
                    isSelected: showComments,
                    onPressed: () {
                      router.reset();
                      setState(() => showComments = !showComments);
                    },
                    icon: const Icon(Icons.chat_bubble_outline),
                  ),
                ],
              ),
              body: Column(
                children: [
                  if (toolbarDocked && toolbarLayout.dock == ToolbarDock.top)
                    buildToolbar(sheetReady: sheetReady),
                  Expanded(
                    child: Stack(
                      key: _toolbarPaneKey,
                      children: [
                        Padding(
                          padding: EdgeInsets.only(
                            right: showChatGpt && dockChatGpt
                                ? chatPanelWidth
                                : 0,
                          ),
                          child: Row(
                            children: [
                              if (toolbarDocked &&
                                  toolbarLayout.dock == ToolbarDock.left)
                                buildToolbar(sheetReady: sheetReady),
                              if (showPages)
                                PagePanel(
                                  pages: controller.notebook.pages
                                      .map(thumbnailPage)
                                      .toList(),
                                  currentPage: pageIndex,
                                  onPage: changePage,
                                  onPageLongPress: reading ? null : managePage,
                                  onAdd: reading ? null : addPage,
                                  pdf: widget.pdf,
                                ),
                              Expanded(
                                child: LayoutBuilder(builder: buildDocument),
                              ),
                              if (toolbarDocked &&
                                  toolbarLayout.dock == ToolbarDock.right)
                                buildToolbar(sheetReady: sheetReady),
                              if (showComments && sheetReady)
                                CommentsPanel(
                                  comments: currentPage.comments,
                                  onOpen: openComment,
                                  onClose: () {
                                    router.reset();
                                    setState(() => showComments = false);
                                  },
                                  onAdd: reading ? null : placeComment,
                                  onDelete: reading ? null : deleteComment,
                                  player: audioPlayer,
                                ),
                              if (showRecording && notebookAudio != null)
                                RecordingPanel(
                                  session: notebookAudio!,
                                  controller: controller,
                                  onClose: () =>
                                      setState(() => showRecording = false),
                                ),
                            ],
                          ),
                        ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: Column(
                            children: [
                              if (exporting)
                                const LinearProgressIndicator(minHeight: 2),
                              if (!sheetReady)
                                if (failedPages.contains(currentPage))
                                  MaterialBanner(
                                    content: const Text(
                                      'No se pudo cargar la hoja.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => setState(
                                          () => failedPages.remove(currentPage),
                                        ),
                                        child: const Text('Reintentar'),
                                      ),
                                    ],
                                  )
                                else
                                  const IgnorePointer(
                                    child: Padding(
                                      padding: EdgeInsets.all(6),
                                      child: Text('Cargando hoja…'),
                                    ),
                                  ),
                              if (placingComment)
                                MaterialBanner(
                                  content: const Text(
                                    'Elegí un lugar de la hoja para tu comentario.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => setState(
                                        () => placingComment = false,
                                      ),
                                      child: const Text('Cancelar'),
                                    ),
                                  ],
                                ),
                              if (exporting)
                                const Padding(
                                  padding: EdgeInsets.all(6),
                                  child: Text(
                                    'Preparando PDF… Podés seguir anotando.',
                                  ),
                                ),
                              if (pdfError != null)
                                MaterialBanner(
                                  content: Text(
                                    pdfError is PdfPasswordException
                                        ? 'Este PDF necesita su contraseña.'
                                        : 'No se pudo mostrar el fondo PDF.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed:
                                          pdfError is PdfPasswordException
                                          ? () => unlockPdf()
                                          : () => setState(() {
                                              pdfError = null;
                                              pdfRenderVersion++;
                                              neighborKey = null;
                                            }),
                                      child: Text(
                                        pdfError is PdfPasswordException
                                            ? 'Desbloquear'
                                            : 'Reintentar',
                                      ),
                                    ),
                                  ],
                                ),
                              if (controller.savingError != null)
                                MaterialBanner(
                                  content: const Text(
                                    'No se pudo guardar. Tus cambios siguen en memoria.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: controller.retrySave,
                                      child: const Text('Reintentar'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (!_isAndroid && !reading && _toolbarFloating)
                          _floatingToolbar(sheetReady: sheetReady),
                        if (openedChatGpt && hasChatGpt)
                          Positioned.fill(
                            left: dockChatGpt
                                ? MediaQuery.sizeOf(context).width -
                                      chatPanelWidth
                                : 0,
                            child: Offstage(
                              offstage: !showChatGpt,
                              child: ExcludeFocus(
                                excluding: !showChatGpt || !widget.active,
                                child: FocusScope(
                                  node: chatFocus,
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: FractionallySizedBox(
                                      widthFactor: 1,
                                      heightFactor:
                                          dockChatGpt ||
                                              MediaQuery.viewInsetsOf(
                                                    context,
                                                  ).bottom >
                                                  0
                                          ? 1
                                          : .88,
                                      child: NotebookStudyPanel(
                                        notebook: controller.notebook,
                                        client: widget.chatGpt!,
                                        service: widget.studyService!,
                                        store: widget.chatStore!,
                                        pdf: widget.pdf,
                                        onOpenPage: openStudyPage,
                                        onClose: toggleChatGpt,
                                        onRequestChanged: (request) =>
                                            studyRequest = request,
                                        unlockPdf: (id) =>
                                            mounted &&
                                                widget.active &&
                                                !closing &&
                                                widget.pdf != null
                                            ? unlockPdf(assetId: id)
                                            : Future.value(false),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Material(
                      color: Theme.of(context).colorScheme.surface,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle_outline,
                                size: 16,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              if (MediaQuery.sizeOf(context).width >= 1100)
                                SizedBox(
                                  width: 180,
                                  child:
                                      controller.saving ||
                                          controller.savingError != null
                                      ? Text(
                                          controller.saving
                                              ? 'Guardando…'
                                              : controller.savingError != null
                                              ? 'Guardado pendiente'
                                              : 'Guardado en este dispositivo',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        )
                                      : CloudStatus(cloud: widget.cloud),
                                ),
                              IconButton(
                                tooltip: 'Hoja anterior',
                                onPressed: pageIndex > 0
                                    ? () => changePage(pageIndex - 1)
                                    : null,
                                icon: const Icon(Icons.chevron_left, size: 20),
                              ),
                              Tooltip(
                                message: 'Hoja actual',
                                child: Text(
                                  '${pageIndex + 1}/${controller.notebook.pages.length}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Hoja siguiente',
                                onPressed:
                                    pageIndex + 1 <
                                        controller.notebook.pages.length
                                    ? () => changePage(pageIndex + 1)
                                    : null,
                                icon: const Icon(Icons.chevron_right, size: 20),
                              ),
                              if (!reading)
                                IconButton(
                                  tooltip: 'Agregar hoja',
                                  onPressed: addPage,
                                  icon: const Icon(
                                    Icons.note_add_outlined,
                                    size: 20,
                                  ),
                                ),
                              Container(
                                width: 1,
                                height: 24,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                color: Theme.of(
                                  context,
                                ).colorScheme.outlineVariant,
                              ),
                              ListenableBuilder(
                                listenable: zoomFitChanges,
                                builder: (context, _) => ZoomControls(
                                  onOpenMenu: router.reset,
                                  scale: view.scale,
                                  locked: view.zoomLocked,
                                  horizontalLocked: view.horizontalLocked,
                                  onHorizontalLock: () {
                                    router.reset();
                                    setState(
                                      () => view.horizontalLocked =
                                          !view.horizontalLocked,
                                    );
                                  },
                                  onZoom: zoom,
                                  onScale: (value) {
                                    if (viewSize != null && !router.isWriting) {
                                      setState(
                                        () => view.setScale(
                                          value,
                                          math.Point(
                                            viewSize!.width / 2,
                                            viewSize!.height / 2,
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                  onFit: () {
                                    router.reset();
                                    setState(() => fittedPage = null);
                                  },
                                  onFitWidth: () {
                                    if (viewSize != null && !router.isWriting) {
                                      setState(() {
                                        view.fitWidth(
                                          viewSize!.width,
                                          viewSize!.height,
                                          page.width,
                                          page.height,
                                        );
                                        view.tx -=
                                            layout.rect(pageIndex).left *
                                            view.scale;
                                        view.ty -=
                                            layout.rect(pageIndex).top *
                                            view.scale;
                                      });
                                    }
                                  },
                                  onLock: () {
                                    router.reset();
                                    setState(
                                      () => view.zoomLocked = !view.zoomLocked,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _SelectionDrag {
  _SelectionDrag({
    required this.pageId,
    required this.ids,
    required this.frame,
    required this.pointer,
    required int handle,
    required Offset at,
  }) : rotating = handle == 4,
       pivot = handle == 4 ? frame.center : frame.corners[(handle + 2) % 4],
       initial = at;

  final String pageId;
  final Set<String> ids;
  final SelectionFrame frame;
  final int pointer;
  final bool rotating;
  final Offset pivot, initial;
  double change = 0;

  bool get changed => change.abs() > .001;

  void update(Offset point) {
    final from = initial - pivot;
    final to = point - pivot;
    if (from.distanceSquared < .0001) return;
    if (rotating) {
      if (to.distanceSquared < .0001) return;
      final radians = to.direction - from.direction;
      change = math.atan2(math.sin(radians), math.cos(radians));
    } else {
      final projection =
          (from.dx * to.dx + from.dy * to.dy) / from.distanceSquared;
      change = projection.clamp(.05, 8.0) - 1;
    }
  }

  SelectionFrame get previewFrame =>
      rotating ? frame.rotatedBy(change) : frame.scaledFrom(pivot, 1 + change);

  NotebookPage apply(NotebookPage page) => rotating
      ? SelectionOperations.rotate(page, ids, change, pivot: pivot)
      : SelectionOperations.scale(page, ids, 1 + change, pivot: pivot);
}

class _SelectionPainter extends CustomPainter {
  _SelectionPainter(this.page, this.ids, this.rectangle, this.scale);
  final NotebookPage page;
  final Set<String> ids;
  final Rect? rectangle;
  final double scale;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = nalaAnnotation
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / scale;
    for (final stroke in page.strokes) {
      if (ids.contains(stroke.id)) {
        canvas.drawRect(StrokeGeometry.bounds(stroke).inflate(3), paint);
      }
    }
    for (final object in page.objects) {
      if (ids.contains(object.id)) {
        canvas.drawRect(
          SelectionOperations.objectBounds(object).inflate(3),
          paint,
        );
      }
    }
    if (rectangle != null) {
      canvas.drawRect(
        rectangle!,
        Paint()..color = nalaAnnotation.withAlpha(24),
      );
      canvas.drawRect(rectangle!, paint);
    }
  }

  @override
  bool shouldRepaint(_SelectionPainter old) => true;
}

class _EditMarkdownDialog extends StatefulWidget {
  const _EditMarkdownDialog({required this.markdown});

  final String markdown;

  @override
  State<_EditMarkdownDialog> createState() => _EditMarkdownDialogState();
}

class _EditMarkdownDialogState extends State<_EditMarkdownDialog> {
  late final text = TextEditingController(text: widget.markdown);

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Editar Markdown'),
    scrollable: true,
    content: SizedBox(
      width: 520,
      height: 240,
      child: TextField(
        controller: text,
        expands: true,
        maxLines: null,
        minLines: null,
        textAlignVertical: TextAlignVertical.top,
        decoration: const InputDecoration(
          labelText: 'Markdown',
          border: OutlineInputBorder(),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      ValueListenableBuilder(
        valueListenable: text,
        builder: (context, value, _) => FilledButton(
          onPressed: value.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, value.text),
          child: const Text('Guardar'),
        ),
      ),
    ],
  );
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.title});
  final String title;
  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final text = TextEditingController(text: widget.title);
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Renombrar cuaderno'),
    content: TextField(
      controller: text,
      autofocus: true,
      decoration: const InputDecoration(labelText: 'Nombre del cuaderno'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, text.text),
        child: const Text('Guardar'),
      ),
    ],
  );
}
