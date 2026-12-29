import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import '../widgets/appearance_panel.dart';
import '../widgets/directory_panel.dart';
import '../widgets/find_bar.dart';
import '../widgets/github_panel.dart';
import '../widgets/outline_panel.dart';
import '../widgets/reader_controls.dart';
import '../widgets/reader_webview.dart';
import '../widgets/source_viewer_bar.dart';
import '../widgets/windows_title_bar.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.controller,
    this.webViewBuilder,
  });
  final ReaderController controller;
  final WidgetBuilder? webViewBuilder;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  ReaderController get reader => widget.controller;
  final _scaffold = GlobalKey<ScaffoldState>();
  final _popover = ShadPopoverController();
  final _findFocus = FocusNode();
  bool _focus = false;
  bool get _directoryVisible => !_focus && reader.preferences.showDirectory;
  bool get _outlineVisible => !_focus && reader.preferences.showOutline;

  static const _nativeKeys = MethodChannel('com.eggplant.markdown/shortcuts');

  @override
  void initState() {
    super.initState();
    _nativeKeys.setMethodCallHandler((call) async {
      if (call.method != 'key' || !mounted || reader.atHome) return;
      final key = call.arguments == '+' ? '=' : call.arguments;
      for (final entry in _shortcuts(
        MediaQuery.sizeOf(context).width,
      ).entries) {
        if (entry.key.trigger.keyLabel.toLowerCase() == key) {
          entry.value();
          break;
        }
      }
    });
  }

  @override
  void dispose() {
    _nativeKeys.setMethodCallHandler(null);
    _popover.dispose();
    _findFocus.dispose();
    super.dispose();
  }

  void _escape() {
    final scaffold = _scaffold.currentState!;
    if (_popover.isOpen) {
      _popover.hide();
    } else if (scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
    } else if (scaffold.isEndDrawerOpen) {
      scaffold.closeEndDrawer();
    } else if (reader.find.isOpen) {
      reader.closeFind();
    } else if (reader.isSource) {
      reader.back();
    } else if (_focus) {
      setState(() => _focus = false);
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  void _back() {
    if (reader.find.isOpen ||
        _popover.isOpen ||
        _scaffold.currentState?.isDrawerOpen == true ||
        _scaffold.currentState?.isEndDrawerOpen == true) {
      _escape();
    } else if (reader.history.canGoBack) {
      reader.back();
    } else {
      reader.home();
    }
  }

  void _setSidebars({bool? directory, bool? outline}) {
    if (_focus) setState(() => _focus = false);
    reader.setPreferences(
      reader.preferences.copyWith(
        showDirectory: directory,
        showOutline: outline,
      ),
    );
  }

  void _directory() {
    if (!reader.workspace!.isFolder || reader.isSource) return;
    if (context.wide) {
      _setSidebars(directory: !_directoryVisible);
    } else {
      _scaffold.currentState?.openDrawer();
    }
  }

  void _outline() {
    if (context.phone) {
      _sheet(outline: true);
    } else if (context.wide) {
      _setSidebars(outline: !_outlineVisible);
    } else {
      _scaffold.currentState?.openEndDrawer();
    }
  }

  void _sheet({bool outline = false}) {
    final c = context.readerColors;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: c.surfaceElevated,
      barrierColor: c.backdrop,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ReaderRadii.sheet),
        ),
      ),
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height;
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 9, bottom: 4),
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(ReaderRadii.pill),
                ),
              ),
              if (outline)
                Flexible(
                  child: SizedBox(
                    height: height * .62 - 17,
                    child: ListenableBuilder(
                      listenable: reader,
                      builder: (_, _) => OutlinePanel(
                        controller: reader,
                        close: () => Navigator.pop(sheetContext),
                      ),
                    ),
                  ),
                )
              else
                Flexible(child: AppearancePanel(controller: reader)),
            ],
          ),
        );
      },
    );
  }

  void _find() {
    reader.openFind();
    _findFocus.requestFocus();
  }

  Map<SingleActivator, VoidCallback> _shortcuts(double width) {
    void adjust(int step) =>
        reader.setFontSize(reader.preferences.effectiveFontSize(width) + step);
    void increase() => adjust(1);
    return {
      const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _find,
      const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true):
          reader.back,
      const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true):
          reader.forward,
      const SingleActivator(LogicalKeyboardKey.backslash, meta: true):
          _directory,
      const SingleActivator(LogicalKeyboardKey.equal, meta: true): increase,
      const SingleActivator(LogicalKeyboardKey.equal, meta: true, shift: true):
          increase,
      const SingleActivator(LogicalKeyboardKey.numpadAdd, meta: true): increase,
      const SingleActivator(LogicalKeyboardKey.minus, meta: true): () =>
          adjust(-1),
      const SingleActivator(LogicalKeyboardKey.digit0, meta: true):
          reader.resetSize,
      const SingleActivator(LogicalKeyboardKey.escape): _escape,
    };
  }

  Widget _appearance() {
    final c = context.readerColors;
    if (context.phone) return ReaderButton(LucideIcons.type, '阅读外观', _sheet);
    return ShadPopover(
      controller: _popover,
      padding: EdgeInsets.zero,
      decoration: ShadDecoration(
        color: c.surfaceElevated,
        border: ShadBorder.all(
          radius: BorderRadius.circular(ReaderRadii.card),
          color: c.border,
          width: 1,
        ),
      ),
      popover: (_) => ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 320,
          maxHeight: math.max(120, MediaQuery.sizeOf(context).height - 80),
        ),
        child: AppearancePanel(controller: reader),
      ),
      child: ReaderButton(LucideIcons.type, '阅读外观', _popover.toggle),
    );
  }

  Widget _toolbar(bool folder) {
    final c = context.readerColors;
    final phone = context.phone;
    final wide = context.wide;
    final workspace = reader.workspace!;
    final history = reader.history;
    final title = _titleContent(c, folder, phone, workspace.name);
    return Row(
      children: [
        if (folder)
          ReaderButton(
            LucideIcons.panelLeft,
            '目录',
            _directory,
            active: wide && _directoryVisible,
          ),
        if (!phone || !folder)
          ReaderButton(LucideIcons.house, '首页', reader.home),
        if (!phone || history.canGoBack)
          ReaderButton(
            LucideIcons.chevronLeft,
            '后退',
            history.canGoBack ? reader.back : null,
          ),
        if (!phone)
          ReaderButton(
            LucideIcons.chevronRight,
            '前进',
            history.canGoForward ? reader.forward : null,
          ),
        Expanded(
          child: ReaderMetrics.windows
              ? WindowDragArea(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: wide ? context.captionWidth : 0,
                    ),
                    child: title,
                  ),
                )
              : phone
              ? GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _outline,
                  child: title,
                )
              : title,
        ),
        if (reader.isGitHub && !folder)
          ReaderButton(
            LucideIcons.gitBranch,
            'GitHub 仓库',
            () => showGitHubPanel(context, reader),
          ),
        if (phone) ReaderButton(LucideIcons.listTree, '本文大纲', _outline),
        ReaderButton(
          LucideIcons.search,
          '文内查找',
          _find,
          active: reader.find.isOpen,
        ),
        _appearance(),
        if (wide)
          ReaderButton(
            _focus ? LucideIcons.minimize2 : LucideIcons.maximize2,
            _focus ? '退出专注' : '专注模式',
            () => setState(() => _focus = !_focus),
            active: _focus,
          ),
        if (!phone)
          ReaderButton(
            LucideIcons.panelRight,
            '切换大纲',
            _outline,
            active: wide && _outlineVisible,
          ),
      ],
    );
  }

  Widget _titleContent(
    ReaderColors c,
    bool folder,
    bool phone,
    String workspaceName,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                reader.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: uiText(
                  c.textPrimary,
                  size: 14.5,
                  weight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ),
            if (!phone && folder && MediaQuery.sizeOf(context).width >= 760)
              Container(
                constraints: BoxConstraints(
                  maxWidth: ReaderMetrics.workspaceBadgeWidth,
                ),
                margin: const EdgeInsets.only(left: 10),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(ReaderRadii.pill),
                ),
                child: Text(
                  workspaceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: uiText(
                    c.textMuted,
                    size: 11.5,
                    weight: FontWeight.w400,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// On phones the toolbar floats over the web view instead of sharing the
  /// column with it, so hiding it never resizes the viewport mid-scroll.
  bool get _overlayChrome =>
      context.phone &&
      !ReaderMetrics.windows &&
      !reader.isSource &&
      !reader.find.isOpen;

  double get _chromeHeight =>
      context.touch && !ReaderMetrics.windows ? 48 : context.titleBarHeight;

  Widget _chrome(bool folder) {
    final c = context.readerColors;
    final hidden = _overlayChrome && reader.barHidden;
    final height = context.titleBarHeight;
    return ClipRect(
      child: AnimatedAlign(
        alignment: Alignment.bottomCenter,
        heightFactor: hidden ? 0 : 1,
        curve: Curves.easeOut,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        child: SizedBox(
          height: _chromeHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: Container(
                  height: height,
                  decoration: BoxDecoration(
                    color: c.toolbarBg,
                    border: Border(bottom: BorderSide(color: c.border)),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(
                  left: context.mac
                      ? 76
                      : context.phone
                      ? 0
                      : 8,
                  right: ReaderMetrics.windows
                      ? context.captionWidth + ReaderMetrics.captionGap
                      : context.phone
                      ? 0
                      : 8,
                ),
                child: ReaderToolbar(
                  child: reader.isSource
                      ? SourceViewerBar(controller: reader)
                      : _toolbar(folder),
                ),
              ),
              if (ReaderMetrics.windows)
                Positioned(
                  right: context.captionWidth,
                  top: ReaderMetrics.captionDividerInset,
                  bottom: ReaderMetrics.captionDividerInset,
                  child: VerticalDivider(width: 1, color: c.border),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final width = MediaQuery.sizeOf(context).width;
    final phone = context.phone;
    final wide = context.wide;
    final panels = ReaderMetrics.sidebars(width);
    return ListenableBuilder(
      listenable: reader,
      builder: (context, _) {
        if (reader.atHome) return const SizedBox.shrink();
        final folder = reader.workspace!.isFolder && !reader.isSource;
        final overlay = _overlayChrome;
        return GitHubTokenPrompt(
          controller: reader,
          child: CallbackShortcuts(
            bindings: _shortcuts(width),
            child: Focus(
              autofocus: true,
              child: PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) _back();
                },
                child: Scaffold(
                  key: _scaffold,
                  backgroundColor: c.readerBg,
                  drawerScrimColor: c.backdrop,
                  drawer: !wide && folder
                      ? Drawer(
                          width: phone ? math.min(320, width * .82) : 260,
                          shape: const RoundedRectangleBorder(),
                          backgroundColor: c.sidebarBg,
                          child: SafeArea(
                            child: DirectoryPanel(
                              key: ValueKey(reader.workspace!.location),
                              controller: reader,
                              onGitHub: () => showGitHubPanel(context, reader),
                              close: () =>
                                  _scaffold.currentState?.closeDrawer(),
                            ),
                          ),
                        )
                      : null,
                  endDrawer: !phone && !wide && !reader.isSource
                      ? Drawer(
                          width: 310,
                          shape: const RoundedRectangleBorder(),
                          backgroundColor: c.sidebarBg,
                          child: SafeArea(
                            child: OutlinePanel(
                              controller: reader,
                              close: () =>
                                  _scaffold.currentState?.closeEndDrawer(),
                            ),
                          ),
                        )
                      : null,
                  body: SafeArea(
                    top: !ReaderMetrics.windows,
                    child: Stack(
                      children: [
                        Column(
                          children: [
                            overlay ? const SizedBox.shrink() : _chrome(folder),
                            if (phone || reader.busy)
                              SizedBox(
                                height: 2,
                                child: reader.busy
                                    ? LinearProgressIndicator(
                                        color: c.accent,
                                        backgroundColor: c.border,
                                      )
                                    : ValueListenableBuilder<double>(
                                        valueListenable: reader.scrollProgress,
                                        builder: (_, progress, _) => Align(
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: progress,
                                            child: ColoredBox(
                                              color: c.accent.withValues(
                                                alpha: .7,
                                              ),
                                              child: const SizedBox.expand(),
                                            ),
                                          ),
                                        ),
                                      ),
                              ),
                            if (reader.find.isOpen)
                              FindBar(
                                controller: reader,
                                focusNode: _findFocus,
                              ),
                            Expanded(
                              key: const ValueKey('readingArea'),
                              child: Row(
                                children: [
                                  if (wide && folder && _directoryVisible) ...[
                                    SizedBox(
                                      width: panels.directory,
                                      child: DirectoryPanel(
                                        key: ValueKey(
                                          reader.workspace!.location,
                                        ),
                                        controller: reader,
                                        onGitHub: () =>
                                            showGitHubPanel(context, reader),
                                      ),
                                    ),
                                    VerticalDivider(
                                      width: 1,
                                      thickness: 1,
                                      color: c.border,
                                    ),
                                  ],
                                  Expanded(
                                    key: const ValueKey('body'),
                                    child:
                                        widget.webViewBuilder?.call(context) ??
                                        ReaderWebView(
                                          controller: reader,
                                          topInset: overlay ? _chromeHeight : 0,
                                        ),
                                  ),
                                  if (wide &&
                                      !reader.isSource &&
                                      _outlineVisible) ...[
                                    VerticalDivider(
                                      width: 1,
                                      thickness: 1,
                                      color: c.border,
                                    ),
                                    SizedBox(
                                      width: panels.outline,
                                      child: OutlinePanel(controller: reader),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (overlay)
                          Positioned(
                            top: 2, // below the reading-progress hairline
                            left: 0,
                            right: 0,
                            child: _chrome(folder),
                          ),
                        ReaderStatus(reader),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
