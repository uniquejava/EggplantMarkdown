import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import 'reader_controls.dart';

class FindBar extends StatelessWidget {
  const FindBar({super.key, required this.controller, required this.focusNode});
  final ReaderController controller;
  final FocusNode focusNode;
  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final find = controller.find;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: c.toolbarBg,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 360,
                maxHeight: context.touch ? 48 : 34,
              ),
              child: ShadInput(
                autofocus: true,
                focusNode: focusNode,
                initialValue: find.query,
                textInputAction: TextInputAction.search,
                onEditingComplete: () {},
                onSubmitted: (_) => controller.nextMatch(),
                onChanged: controller.search,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                placeholder: const Text(
                  '在本文中查找',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  '${find.current} / ${find.total}',
                  style: ReaderTypography.mono(
                    find.total == 0 && find.query.isNotEmpty
                        ? c.danger
                        : c.textMuted,
                    size: 11.5,
                  ),
                ),
              ),
            ),
          ),
          ReaderButton(
            LucideIcons.chevronUp,
            '上一个',
            () => controller.nextMatch(previous: true),
          ),
          ReaderButton(LucideIcons.chevronDown, '下一个', controller.nextMatch),
          ReaderButton(LucideIcons.x, '关闭查找', controller.closeFind),
        ],
      ),
    );
  }
}
