import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../domain/link_resolver.dart';
import '../../services/window_chrome.dart';
import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import 'reader_controls.dart';
import 'windows_title_bar.dart';

class SourceViewerBar extends StatefulWidget {
  const SourceViewerBar({super.key, required this.controller});
  final ReaderController controller;
  @override
  State<SourceViewerBar> createState() => _SourceViewerBarState();
}

class _SourceViewerBarState extends State<SourceViewerBar> {
  Timer? _timer;
  bool _copied = false;
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.controller.content));
    if (!mounted) return;
    setState(() => _copied = true);
    _timer?.cancel();
    _timer = Timer(
      const Duration(seconds: 2),
      () => setState(() => _copied = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final reader = widget.controller;
    final path = Text(
      reader.relPath,
      style: ReaderTypography.mono(c.textPrimary, size: 13),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return Row(
      children: [
        ReaderButton(LucideIcons.arrowLeft, '返回文章', reader.back),
        const SizedBox(width: 6),
        Expanded(
          child: ReaderMetrics.windows
              ? WindowDragArea(child: path)
              : context.mac
              ? GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: () =>
                      unawaited(WindowChrome.titleBarDoubleClick()),
                  child: Row(
                    children: [
                      Expanded(child: path),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(ReaderRadii.pill),
                        ),
                        child: Text(
                          sourceBadge(reader.relPath),
                          style: ReaderTypography.mono(
                            c.textSecondary,
                            size: 11.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : path,
        ),
        if (!context.mac)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: BorderRadius.circular(ReaderRadii.pill),
            ),
            child: Text(
              sourceBadge(reader.relPath),
              style: ReaderTypography.mono(c.textSecondary, size: 11.5),
            ),
          ),
        const SizedBox(width: 6),
        if (context.mac) const PinWindowButton(),
        ReaderButton(
          _copied ? LucideIcons.check : LucideIcons.copy,
          '复制全文',
          _copy,
          active: _copied,
        ),
      ],
    );
  }
}
