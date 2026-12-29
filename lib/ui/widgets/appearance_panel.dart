import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import 'reader_controls.dart';

class AppearancePanel extends StatelessWidget {
  const AppearancePanel({super.key, required this.controller});
  final ReaderController controller;

  Widget _preview(BuildContext context, bool dark) {
    final c = context.readerColors;
    final sample = dark ? ReaderColors.dark : ReaderColors.light;
    final selected = dark == controller.preferences.isDark;
    return Expanded(
      child: ShadButton.ghost(
        expands: true,
        height: 92,
        padding: const EdgeInsets.all(8),
        onPressed: () => controller.setPreferences(
          controller.preferences.copyWith(isDark: dark),
        ),
        backgroundColor: selected ? c.accentSoft : c.surfaceSubtle,
        hoverBackgroundColor: c.hoverBg,
        decoration: ShadDecoration(
          border: ShadBorder.all(
            color: selected ? c.accent : c.border,
            width: 1,
            radius: BorderRadius.circular(ReaderRadii.control),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: sample.readerBg,
                borderRadius: BorderRadius.circular(ReaderRadii.control),
              ),
              child: Column(
                children: [
                  for (final line in [
                    (0.65, dark ? sample.link : sample.accent),
                    (0.9, sample.textSecondary),
                    (0.45, dark ? sample.warning : sample.danger),
                  ])
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: line.$1,
                      child: Container(
                        height: 4,
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        decoration: BoxDecoration(
                          color: line.$2,
                          borderRadius: BorderRadius.circular(ReaderRadii.pill),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              dark ? '深色 · Dark Purple' : '浅色 · 纸墨',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: uiText(c.textPrimary, size: 11.5),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final width = MediaQuery.sizeOf(context).width;
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) {
        final prefs = controller.preferences;
        final size = prefs.effectiveFontSize(width);
        final label = uiText(c.textSecondary, size: 12.5);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('外观主题', style: label),
              const SizedBox(height: 9),
              Row(
                children: [
                  _preview(context, true),
                  const SizedBox(width: 10),
                  _preview(context, false),
                ],
              ),
              const SizedBox(height: 18),
              Text('正文字号', style: label),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final step in [-1, 1]) ...[
                    if (step == 1)
                      SizedBox(
                        width: 64,
                        child: Text(
                          '${size}px',
                          textAlign: TextAlign.center,
                          style: ReaderTypography.mono(c.textPrimary, size: 13),
                        ),
                      ),
                    ShadButton.outline(
                      width: 48,
                      height: context.touch ? 48 : 34,
                      padding: EdgeInsets.zero,
                      backgroundColor: c.surfaceElevated,
                      hoverBackgroundColor: c.hoverBg,
                      foregroundColor: c.textPrimary,
                      hoverForegroundColor: c.textPrimary,
                      enabled: step < 0 ? size > 12 : size < 22,
                      onPressed: () => controller.setFontSize(size + step),
                      child: Text(step < 0 ? 'A−' : 'A+'),
                    ),
                  ],
                  if (size != prefs.defaultFontSize(width))
                    Expanded(
                      child: ShadButton.ghost(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        height: context.touch ? 48 : 34,
                        foregroundColor: c.accent,
                        onPressed: controller.resetSize,
                        child: Text(
                          '恢复默认',
                          style: uiText(c.accent, size: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
              if (!context.phone) ...[
                const SizedBox(height: 18),
                Text('版心宽度', style: label),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: c.surfaceSubtle,
                    borderRadius: BorderRadius.circular(ReaderRadii.control),
                  ),
                  padding: const EdgeInsets.all(3),
                  child: Row(
                    children: [
                      for (final comfort in [true, false])
                        Expanded(
                          child: ShadButton.ghost(
                            height: context.touch ? 48 : 32,
                            padding: EdgeInsets.zero,
                            backgroundColor: prefs.comfortWidth == comfort
                                ? c.surfaceElevated
                                : c.surfaceSubtle,
                            foregroundColor: prefs.comfortWidth == comfort
                                ? c.accent
                                : c.textSecondary,
                            onPressed: () => controller.setPreferences(
                              prefs.copyWith(comfortWidth: comfort),
                            ),
                            child: Text(comfort ? '舒适居中' : '铺满窗口'),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              Divider(height: 28, color: c.border),
              ShadSwitch(
                value: prefs.resumeOnStartup,
                onChanged: (value) => controller.setPreferences(
                  prefs.copyWith(resumeOnStartup: value),
                ),
                padding: EdgeInsets.zero,
                label: Container(
                  width: double.infinity,
                  constraints: BoxConstraints(
                    minHeight: context.touch
                        ? ReaderMetrics.touchToolSize
                        : ReaderMetrics.desktopToolSize,
                  ),
                  alignment: Alignment.centerLeft,
                  color: Colors.transparent,
                  padding: const EdgeInsets.only(left: 10),
                  child: Text('启动时继续上次阅读', style: uiText(c.textPrimary)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
