import 'dart:async';

import 'package:flutter/material.dart';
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
    this.selected = false,
    this.background,
    this.outlined = false,
    this.indicator = 2.5,
  });
  final Widget child;
  final VoidCallback onTap;
  final bool selected, outlined;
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
            child: Container(
              decoration: BoxDecoration(
                color: widget.selected
                    ? c.selectedBg
                    : hovered || pressed
                    ? c.hoverBg
                    : widget.background,
                borderRadius: BorderRadius.circular(
                  widget.outlined ? ReaderRadii.card : ReaderRadii.control,
                ),
                border: focused || widget.outlined
                    ? Border.all(color: focused ? c.accent : c.border)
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
