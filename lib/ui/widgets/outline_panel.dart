import 'package:flutter/material.dart';

import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import 'reader_controls.dart';

class OutlinePanel extends StatelessWidget {
  const OutlinePanel({super.key, required this.controller, this.close});
  final ReaderController controller;
  final VoidCallback? close;
  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final items = controller.headings;
    return ColoredBox(
      color: context.phone ? c.surfaceElevated : c.sidebarBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '本文大纲',
                        style: uiText(c.textPrimary, weight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${items.length} 节',
                      style: ReaderTypography.mono(c.textMuted, size: 11.5),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  controller.title,
                  style: uiText(
                    c.textMuted,
                    size: 11.5,
                    weight: FontWeight.w400,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final h = items[i];
                      final active = h.id == controller.activeHeading;
                      final depth = (h.level - 2).clamp(0, 2);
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
                            minHeight: context.touch ? 48 : 36,
                          ),
                          padding: EdgeInsets.fromLTRB(
                            12 + depth * 14.0,
                            7,
                            10,
                            7,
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
                              size: const [13.5, 13.0, 12.0][depth],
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
