import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import 'appearance_panel.dart';
import 'reader_controls.dart';
import 'reader_sheet.dart';

Future<void> showSettings(
  BuildContext context,
  ReaderController reader, {
  bool showAbout = false,
}) => showReaderSheet<void>(context, (context) {
  final c = context.readerColors;
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 10, 0),
        child: Row(
          children: [
            Text(
              '设置',
              style: uiText(c.textPrimary, size: 17, weight: FontWeight.w600),
            ),
            const Spacer(),
            if (showAbout) const AboutButton(),
            ReaderButton(LucideIcons.x, '关闭设置', () => Navigator.pop(context)),
          ],
        ),
      ),
      Flexible(child: AppearancePanel(controller: reader)),
    ],
  );
});

class AboutButton extends StatelessWidget {
  const AboutButton({super.key});

  @override
  Widget build(BuildContext context) => ReaderButton(
    LucideIcons.circleQuestionMark,
    '关于',
    () => showReaderSheet<void>(context, (_) => const _About()),
  );
}

class _About extends StatefulWidget {
  const _About();

  @override
  State<_About> createState() => _AboutState();
}

class _AboutState extends State<_About> {
  static const _author = 'uniquejava';
  static const _repository = 'github.com/$_author/EggplantMarkdown';
  static const _url = 'https://$_repository';
  String? _feedback;

  void _report(String? message) {
    if (mounted) setState(() => _feedback = message);
  }

  Future<void> _open() async {
    try {
      if (await launchUrl(
        Uri.parse(_url),
        mode: LaunchMode.externalApplication,
      )) {
        _report(null);
        return;
      }
    } on PlatformException {
      // The address can still be copied if the system has no browser.
    }
    _report('无法打开浏览器，请复制仓库地址');
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(const ClipboardData(text: _url));
      _report('已复制仓库地址');
    } on PlatformException {
      _report('复制失败，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '关于 EggplantMarkdown',
                      style: uiText(
                        c.textPrimary,
                        size: 16,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (appBuildName case final name?)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(ReaderRadii.pill),
                        ),
                        child: Text(
                          appBuildNumber == null
                              ? 'v$name'
                              : 'v$name+$appBuildNumber',
                          style: ReaderTypography.mono(c.accent, size: 11.5),
                        ),
                      ),
                  ],
                ),
              ),
              ReaderButton(LucideIcons.x, '关闭关于', () => Navigator.pop(context)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '© 2026 $_author',
            semanticsLabel: '作者与版权所有者 $_author，2026 年',
            style: uiText(c.textSecondary, size: 12.5),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ReaderRow(
                  onTap: _open,
                  child: Container(
                    constraints: BoxConstraints(
                      minHeight: context.touch
                          ? ReaderMetrics.touchToolSize
                          : ReaderMetrics.desktopToolSize,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            _repository,
                            style: uiText(c.link, size: 12),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(LucideIcons.externalLink, size: 13, color: c.link),
                      ],
                    ),
                  ),
                ),
              ),
              ReaderButton(LucideIcons.copy, '复制仓库地址', _copy),
            ],
          ),
          if (_feedback != null)
            Semantics(
              liveRegion: true,
              child: Text(_feedback!, style: uiText(c.textSecondary, size: 12)),
            ),
        ],
      ),
    );
  }
}
