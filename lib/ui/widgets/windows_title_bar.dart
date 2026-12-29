import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/reader_theme.dart';

const _window = OptionalMethodChannel('com.eggplant.markdown/window');

/// Only the non-interactive part of the toolbar is a native caption. Report
/// its actual bounds so changes to the actions never steal clicks from them.
class WindowDragArea extends StatefulWidget {
  const WindowDragArea({super.key, required this.child});

  final Widget child;

  @override
  State<WindowDragArea> createState() => _WindowDragAreaState();
}

class _WindowDragAreaState extends State<WindowDragArea> {
  Map<String, int>? _last;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.devicePixelRatioOf(context);
    final button = ReaderMetrics.captionButtonWidth(
      MediaQuery.sizeOf(context).width,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject()! as RenderBox;
      final left = box.localToGlobal(Offset.zero).dx;
      final bounds = {
        'dragLeft': (left * scale).ceil(),
        'dragRight': ((left + box.size.width) * scale).ceil(),
        'height': (ReaderMetrics.windowsTitleHeight * scale).ceil(),
        // Round each edge independently. At 125% a button is 57.5px wide.
        'maximizeLeftInset': (2 * button * scale).floor(),
        'maximizeRightInset': (button * scale).floor(),
      };
      if (mapEquals(bounds, _last)) return;
      _last = bounds;
      _window.invokeMethod<void>('layout', bounds);
    });
    return widget.child;
  }
}

/// Keep the window controls above the navigator, including modal barriers.
class WindowsFrame extends StatefulWidget {
  const WindowsFrame({super.key, required this.home, required this.child});
  final bool home;
  final Widget child;

  @override
  State<WindowsFrame> createState() => _WindowsFrameState();
}

class _WindowsFrameState extends State<WindowsFrame> {
  bool _maximized = false;
  bool _maximizeHover = false;

  @override
  void initState() {
    super.initState();
    _window.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'maximized':
          setState(() => _maximized = call.arguments as bool);
        case 'maximizeHover':
          setState(() => _maximizeHover = call.arguments as bool);
      }
    });
  }

  @override
  void dispose() {
    _window.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final media = MediaQuery.of(context);
    final width = ReaderMetrics.captionButtonWidth(media.size.width);
    const height = ReaderMetrics.windowsTitleHeight;
    Widget button(String action, String label, IconData glyph) {
      final close = action == 'close';
      final nativeHover = action == 'toggleMaximize' && _maximizeHover;
      return SizedBox(
        width: width,
        child: IconButton(
          onPressed: () => _window.invokeMethod<void>(action),
          style: ButtonStyle(
            animationDuration: Duration.zero,
            splashFactory: NoSplash.splashFactory,
            shape: const WidgetStatePropertyAll(LinearBorder()),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.pressed)) {
                return close ? ReaderColors.windowClosePressed : c.selectedBg;
              }
              if (states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.focused) ||
                  nativeHover) {
                return close ? ReaderColors.windowCloseHover : c.hoverBg;
              }
              return Colors.transparent;
            }),
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (close && states.isNotEmpty) {
                return ReaderColors.windowCloseForeground;
              }
              return c.textPrimary;
            }),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          ),
          icon: Icon(
            glyph,
            size: ReaderMetrics.captionIconSize,
            semanticLabel: label,
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // Drawers, sheets and dialogs must clear the window controls. Only
        // the reader deliberately extends its own toolbar into this inset.
        MediaQuery(
          data: media.copyWith(
            padding: media.padding.copyWith(top: height),
            viewPadding: media.viewPadding.copyWith(top: height),
          ),
          child: widget.child,
        ),
        if (widget.home)
          Positioned(
            top: 0,
            left: 0,
            right: ReaderMetrics.captionWidth(media.size.width),
            height: height,
            child: const WindowDragArea(child: SizedBox.expand()),
          ),
        Positioned(
          top: 0,
          right: 0,
          height: height,
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                button(
                  'minimize',
                  '最小化',
                  const IconData(0xE921, fontFamily: 'Segoe MDL2 Assets'),
                ),
                button(
                  'toggleMaximize',
                  _maximized ? '还原' : '最大化',
                  _maximized
                      ? const IconData(0xE923, fontFamily: 'Segoe MDL2 Assets')
                      : const IconData(0xE922, fontFamily: 'Segoe MDL2 Assets'),
                ),
                button(
                  'close',
                  '关闭窗口',
                  const IconData(0xE8BB, fontFamily: 'Segoe MDL2 Assets'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
