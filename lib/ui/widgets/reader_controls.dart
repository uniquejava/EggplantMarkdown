import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../services/window_chrome.dart';
import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';

extension ReaderLayout on BuildContext {
  bool get phone => MediaQuery.sizeOf(this).width < 600;
  bool get wide => MediaQuery.sizeOf(this).width >= 1024;
  bool get touch => phone || Theme.of(this).platform == TargetPlatform.android;
  bool get mac => Theme.of(this).platform == TargetPlatform.macOS;
  double get titleBarHeight {
    if (ReaderMetrics.windows) return ReaderMetrics.windowsTitleHeight;
    if (phone) return 48;
    return wide ? 44 : 46;
  }

  double get captionWidth => ReaderMetrics.windows
      ? ReaderMetrics.captionWidth(MediaQuery.sizeOf(this).width)
      : 0;
}

TextStyle uiText(
  Color color, {
  double size = 13.5,
  FontWeight weight = FontWeight.w500,
  double height = 1.4,
}) => TextStyle(
  color: color,
  fontSize: ReaderTypography.uiSize(size),
  fontWeight: weight,
  height: height,
  fontFamilyFallback: ReaderTypography.uiFontFallback,
);

/// Distinguishes the title row from controls in drawers, dialogs and search.
class ReaderToolbar extends InheritedWidget {
  const ReaderToolbar({super.key, required super.child});

  @override
  bool updateShouldNotify(ReaderToolbar oldWidget) => false;
}

class ReaderButton extends StatelessWidget {
  const ReaderButton(
    this.icon,
    this.label,
    this.onPressed, {
    super.key,
    this.active = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final inToolbar =
        context.dependOnInheritedWidgetOfExactType<ReaderToolbar>() != null;
    final compact = inToolbar && ReaderMetrics.windows && context.phone;
    final touch = context.touch && !compact;
    final size = touch
        ? ReaderMetrics.touchToolSize
        : ReaderMetrics.desktopToolSize;
    final button = Semantics(
      label: label,
      child: ShadIconButton.ghost(
        enabled: onPressed != null,
        onPressed: onPressed,
        icon: Icon(icon),
        iconSize: touch
            ? ReaderMetrics.touchIconSize
            : ReaderMetrics.desktopIconSize,
        width: compact ? ReaderMetrics.compactToolWidth : size,
        height: size,
        padding: EdgeInsets.zero,
        foregroundColor: active ? c.accent : c.textSecondary,
        backgroundColor: active ? c.selectedBg : c.hoverBg.withValues(alpha: 0),
        hoverBackgroundColor: c.hoverBg,
        hoverForegroundColor: c.textPrimary,
        pressedBackgroundColor: c.selectedBg,
      ),
    );
    if (touch) {
      // Constrain the outer decoration as well as the icon button itself.
      return inToolbar
          ? SizedBox.square(dimension: size, child: button)
          : button;
    }
    const delay = Duration(milliseconds: 500);
    final style = uiText(c.textPrimary, size: ReaderMetrics.tooltipFontSize);
    // ShadTooltip's delayed hover callback can outlive buttons that unmount
    // right after activation (e.g. closing an outline overlay or drawer).
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      waitDuration: delay,
      textStyle: style,
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(ReaderRadii.control),
      ),
      child: button,
    );
  }
}

class PinWindowButton extends StatelessWidget {
  const PinWindowButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: WindowChrome.alwaysOnTop,
      builder: (_, pinned, _) => ReaderButton(
        LucideIcons.pin,
        pinned ? '取消置顶' : '置顶窗口',
        () => unawaited(WindowChrome.toggleAlwaysOnTop()),
        active: pinned,
      ),
    );
  }
}

/// A row keeps keyboard focus and touch feedback without desktop ink splashes.
class ReaderRow extends StatefulWidget {
  const ReaderRow({
    super.key,
    required this.child,
    required this.onTap,
    this.onSecondaryTapUp,
    this.onLongPressStart,
    this.selected = false,
    this.contextActive = false,
    this.background,
    this.outlined = false,
    this.indicator = 2.5,
  });
  final Widget child;
  final VoidCallback onTap;
  final GestureTapUpCallback? onSecondaryTapUp;
  final GestureLongPressStartCallback? onLongPressStart;
  final bool selected, contextActive, outlined;
  final Color? background;
  final double indicator;

  @override
  State<ReaderRow> createState() => _ReaderRowState();
}

class _ReaderRowState extends State<ReaderRow> {
  bool hovered = false, pressed = false, focused = false;
  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final highlighted = widget.contextActive || hovered || pressed;
    return Semantics(
      button: true,
      selected: widget.selected,
      child: FocusableActionDetector(
        onShowFocusHighlight: (value) => setState(() => focused = value),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => hovered = true),
          onExit: (_) => setState(() => hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onTapDown: (_) => setState(() => pressed = true),
            onTapUp: (_) => setState(() => pressed = false),
            onTapCancel: () => setState(() => pressed = false),
            onSecondaryTapUp: widget.onSecondaryTapUp,
            onLongPressStart: widget.onLongPressStart,
            child: Container(
              decoration: BoxDecoration(
                color: widget.selected
                    ? c.selectedBg
                    : highlighted
                    ? c.hoverBg
                    : widget.background,
                borderRadius: BorderRadius.circular(
                  widget.outlined ? ReaderRadii.card : ReaderRadii.control,
                ),
                border: focused || widget.contextActive || widget.outlined
                    ? Border.all(
                        color: focused
                            ? c.accent
                            : widget.contextActive
                            ? c.accentBorder
                            : c.border,
                      )
                    : null,
              ),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  widget.child,
                  if (widget.selected)
                    Container(
                      width: widget.indicator,
                      height: 20,
                      decoration: BoxDecoration(
                        color: c.accent,
                        borderRadius: BorderRadius.circular(ReaderRadii.pill),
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
}

sealed class ReaderContextMenuEntry {
  const ReaderContextMenuEntry();
}

final class ReaderContextMenuAction extends ReaderContextMenuEntry {
  const ReaderContextMenuAction({
    required this.icon,
    required this.label,
    required this.onSelected,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onSelected;
  final bool enabled;
}

final class ReaderContextMenuDivider extends ReaderContextMenuEntry {
  const ReaderContextMenuDivider();
}

class ReaderContextMenuHandle {
  NavigatorState? _navigator;
  PopupRoute<VoidCallback?>? _route;

  void dismiss() {
    final route = _route;
    final navigator = _navigator;
    _route = null;
    _navigator = null;
    if (route == null || navigator == null || !route.isActive) return;
    void remove() {
      if (route.isActive && navigator.mounted) {
        navigator.removeRoute(route);
      }
    }

    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => remove());
    } else {
      remove();
    }
  }
}

Future<void> showReaderContextMenu(
  BuildContext context, {
  required Offset globalPosition,
  required List<ReaderContextMenuEntry> entries,
  ReaderContextMenuHandle? handle,
}) async {
  if (entries.isEmpty) return;
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = _ReaderContextMenuRoute(
    globalPosition: globalPosition,
    entries: entries,
    reduceMotion: reduceMotion,
  );
  handle?.dismiss();
  handle?._navigator = navigator;
  handle?._route = route;
  final VoidCallback? selected;
  try {
    selected = await navigator.push<VoidCallback?>(route);
  } finally {
    if (handle != null && identical(handle._route, route)) {
      handle._route = null;
      handle._navigator = null;
    }
  }
  if (!context.mounted) return;
  selected?.call();
}

class _ReaderContextMenuRoute extends PopupRoute<VoidCallback?> {
  _ReaderContextMenuRoute({
    required this.globalPosition,
    required this.entries,
    required this.reduceMotion,
  });

  final Offset globalPosition;
  final List<ReaderContextMenuEntry> entries;
  final bool reduceMotion;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => '关闭菜单';

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 110);

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 70);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      removeLeft: true,
      removeRight: true,
      child: FocusScope(
        autofocus: true,
        child: Builder(
          builder: (scopeContext) => CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  Navigator.of(scopeContext).pop(),
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  FocusScope.of(scopeContext).nextFocus(),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  FocusScope.of(scopeContext).previousFocus(),
            },
            child: Focus(
              autofocus: true,
              skipTraversal: true,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onSecondaryTapDown: (_) =>
                          Navigator.of(scopeContext).pop(),
                    ),
                  ),
                  CustomSingleChildLayout(
                    delegate: _ContextMenuPositionDelegate(
                      position: globalPosition,
                      margin: 8,
                    ),
                    child: _ReaderContextMenuSurface(
                      entries: entries,
                      onSelect: (action) =>
                          Navigator.of(scopeContext).pop(action),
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

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reduceMotion) return child;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeIn,
    );
    return FadeTransition(opacity: curved, child: child);
  }
}

class _ContextMenuPositionDelegate extends SingleChildLayoutDelegate {
  const _ContextMenuPositionDelegate({
    required this.position,
    required this.margin,
  });

  final Offset position;
  final double margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        Size(
          (constraints.maxWidth - margin * 2).clamp(0, double.infinity),
          (constraints.maxHeight - margin * 2).clamp(0, double.infinity),
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var x = position.dx;
    var y = position.dy;
    if (x + childSize.width > size.width - margin) {
      x = position.dx - childSize.width;
    }
    if (y + childSize.height > size.height - margin) {
      y = position.dy - childSize.height;
    }
    final maxX = (size.width - childSize.width - margin).clamp(
      margin,
      double.infinity,
    );
    final maxY = (size.height - childSize.height - margin).clamp(
      margin,
      double.infinity,
    );
    return Offset(x.clamp(margin, maxX), y.clamp(margin, maxY));
  }

  @override
  bool shouldRelayout(_ContextMenuPositionDelegate oldDelegate) =>
      oldDelegate.position != position || oldDelegate.margin != margin;
}

class _ReaderContextMenuSurface extends StatelessWidget {
  const _ReaderContextMenuSurface({
    required this.entries,
    required this.onSelect,
  });

  final List<ReaderContextMenuEntry> entries;
  final ValueChanged<VoidCallback> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 196, maxWidth: 260),
        child: IntrinsicWidth(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(ReaderRadii.card),
              border: Border.all(color: c.border, width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.36 : 0.10),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.18 : 0.04),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in entries)
                    switch (entry) {
                      ReaderContextMenuDivider() => Container(
                        height: 1,
                        margin: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        color: c.borderSoft,
                      ),
                      ReaderContextMenuAction() => _ReaderContextMenuTile(
                        action: entry,
                        onSelect: () => onSelect(entry.onSelected),
                      ),
                    },
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReaderContextMenuTile extends StatefulWidget {
  const _ReaderContextMenuTile({required this.action, required this.onSelect});

  final ReaderContextMenuAction action;
  final VoidCallback onSelect;

  @override
  State<_ReaderContextMenuTile> createState() => _ReaderContextMenuTileState();
}

class _ReaderContextMenuTileState extends State<_ReaderContextMenuTile> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final touch = context.touch;
    final enabled = widget.action.enabled;
    final active = enabled && (_hovered || _pressed || _focused);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.action.label,
      child: FocusableActionDetector(
        enabled: enabled,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (enabled) widget.onSelect();
              return null;
            },
          ),
        },
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? widget.onSelect : null,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
            child: Container(
              height: touch ? 48 : 32,
              padding: EdgeInsets.symmetric(horizontal: touch ? 14 : 10),
              decoration: BoxDecoration(
                color: active ? c.hoverBg : Colors.transparent,
                borderRadius: BorderRadius.circular(ReaderRadii.control),
                border: _focused ? Border.all(color: c.accent) : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.action.icon,
                    size: touch ? 16 : 14.5,
                    color: !enabled
                        ? c.textMuted
                        : active
                        ? c.textPrimary
                        : c.textSecondary,
                  ),
                  SizedBox(width: touch ? 12 : 9),
                  Flexible(
                    child: Text(
                      widget.action.label,
                      style: uiText(
                        enabled ? c.textPrimary : c.textMuted,
                        size: touch ? 14 : 13,
                        weight: FontWeight.w400,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
}

class ReaderStatus extends StatelessWidget {
  const ReaderStatus(this.controller, {super.key});
  final ReaderController controller;
  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    if (controller.message == null) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.only(left: 14, top: 6, bottom: 6, right: 4),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(ReaderRadii.card),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  controller.message!,
                  style: uiText(c.textPrimary, size: 13),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (controller.actionLabel != null)
              ShadButton.ghost(
                height: context.touch ? 48 : 32,
                onPressed: controller.messageAction,
                foregroundColor: c.accent,
                child: Text(controller.actionLabel!),
              ),
            ReaderButton(LucideIcons.x, '关闭提示', controller.dismissStatus),
          ],
        ),
      ),
    );
  }
}
