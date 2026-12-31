import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import 'reader_controls.dart';

class OutlinePanel extends StatelessWidget {
  const OutlinePanel({
    super.key,
    required this.controller,
    this.close,
    this.onClose,
    this.alignCloseToTitleBar = false,
    this.background,
  });
  final ReaderController controller;
  final VoidCallback? close;
  final VoidCallback? onClose;
  final bool alignCloseToTitleBar;
  final Color? background;
  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final phone = context.phone;
    final items = controller.headings;
    final titleRow = Row(
      children: [
        Expanded(
          child: Text(
            '本文大纲',
            style: uiText(
              c.textPrimary,
              size: phone ? 13.5 : 13,
              weight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          '${items.length} 节',
          style: ReaderTypography.mono(c.textMuted, size: 11.5),
        ),
        if (onClose != null) ...[
          const SizedBox(width: 4),
          ReaderButton(LucideIcons.x, '关闭大纲', onClose),
        ],
      ],
    );
    return ColoredBox(
      color: background ?? (phone ? c.surfaceElevated : c.sidebarBg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: alignCloseToTitleBar
                ? const EdgeInsets.fromLTRB(14, 0, 8, 10)
                : EdgeInsets.fromLTRB(
                    phone ? 18 : 14,
                    phone
                        ? 16
                        : onClose != null
                        ? 10
                        : 14,
                    phone
                        ? 16
                        : onClose != null
                        ? 8
                        : 12,
                    10,
                  ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (alignCloseToTitleBar)
                  SizedBox(height: context.titleBarHeight, child: titleRow)
                else
                  titleRow,
                SizedBox(height: onClose != null ? 0 : 3),
                Padding(
                  padding: EdgeInsets.only(right: onClose != null ? 6 : 0),
                  child: Text(
                    controller.title,
                    style: uiText(
                      c.textMuted,
                      size: 11.5,
                      weight: FontWeight.w400,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      '本文暂无章节大纲',
                      style: uiText(c.textMuted, size: 13),
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.symmetric(
                      horizontal: phone ? 8 : 6,
                      vertical: 4,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final h = items[i];
                      final active = h.id == controller.activeHeading;
                      final depth = (h.level - 2).clamp(0, 2);
                      final sizes = phone
                          ? const [13.5, 13.0, 12.0]
                          : const [12.5, 12.0, 11.5];
                      return ReaderRow(
                        selected: active,
                        indicator: 2,
                        onTap: () {
                          close?.call();
                          controller.jump(h.id);
                        },
                        child: Container(
                          alignment: Alignment.centerLeft,
                          constraints: BoxConstraints(
                            minHeight: context.touch ? 48 : 32,
                          ),
                          padding: EdgeInsets.fromLTRB(
                            (phone ? 12 : 10) + depth * (phone ? 12.0 : 10.0),
                            phone ? 7 : 6,
                            8,
                            phone ? 7 : 6,
                          ),
                          child: Text(
                            h.text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: uiText(
                              active
                                  ? c.textPrimary
                                  : depth == 2
                                  ? c.textMuted
                                  : c.textSecondary,
                              size: sizes[depth],
                              height: 1.32,
                              weight: depth == 0
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
