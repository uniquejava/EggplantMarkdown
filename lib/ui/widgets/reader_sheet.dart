import 'package:flutter/material.dart';

import '../theme/reader_theme.dart';
import 'reader_controls.dart';

/// Phones get a bottom sheet; tablets and desktop get a centred card.
Future<T?> showReaderSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  double? heightFactor,
}) {
  final c = context.readerColors;
  if (context.phone) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      constraints: heightFactor == null
          ? null
          : BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * heightFactor,
            ),
      useSafeArea: true,
      backgroundColor: c.surfaceElevated,
      barrierColor: c.backdrop,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ReaderRadii.sheet),
        ),
      ),
      builder: (sheetContext) => ColoredBox(
        color: sheetContext.readerColors.surfaceElevated,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 9, bottom: 4),
                  decoration: BoxDecoration(
                    color: sheetContext.readerColors.border,
                    borderRadius: BorderRadius.circular(ReaderRadii.pill),
                  ),
                ),
                Flexible(child: builder(sheetContext)),
              ],
            ),
          ),
        ),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    barrierColor: c.backdrop,
    builder: (dialogContext) => Dialog(
      backgroundColor: dialogContext.readerColors.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ReaderRadii.sheet),
        side: BorderSide(color: dialogContext.readerColors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: builder(dialogContext),
      ),
    ),
  );
}
