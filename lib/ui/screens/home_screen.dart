import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../domain/models.dart';
import '../../services/window_chrome.dart';
import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import '../widgets/github_panel.dart';
import '../widgets/reader_controls.dart';
import '../widgets/settings_panel.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});
  final ReaderController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final settingsHeight =
        8 +
        (context.touch
            ? ReaderMetrics.touchToolSize
            : ReaderMetrics.desktopToolSize);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => GitHubTokenPrompt(
        controller: controller,
        child: Scaffold(
          backgroundColor: c.canvasBg,
          body: SafeArea(
            child: Stack(
              children: [
                Padding(
                  padding: EdgeInsets.only(top: settingsHeight),
                  child: LayoutBuilder(
                    builder: (_, viewport) => SingleChildScrollView(
                      child: Container(
                        alignment: Alignment.center,
                        constraints: BoxConstraints(
                          minHeight: viewport.maxHeight,
                        ),
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 608),
                          padding: EdgeInsets.fromLTRB(
                            24,
                            8,
                            24,
                            settingsHeight + 8,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 54,
                                height: 54,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: c.accentSoft,
                                  border: Border.all(color: c.accentBorder),
                                  borderRadius: BorderRadius.circular(
                                    ReaderRadii.sheet,
                                  ),
                                ),
                                child: Icon(
                                  LucideIcons.bookOpen,
                                  color: c.accent,
                                  size: 26,
                                ),
                              ),
                              const SizedBox(height: 15),
                              Text(
                                'EggplantMarkdown',
                                style: uiText(
                                  c.textPrimary,
                                  size: 22,
                                  weight: FontWeight.w600,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '只读 Markdown 阅读器',
                                style: uiText(
                                  c.textSecondary,
                                  size: 13,
                                  weight: FontWeight.w400,
                                ),
                              ),
                              const SizedBox(height: 28),
                              Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                alignment: WrapAlignment.center,
                                children: [
                                  for (final button in <Widget>[
                                    ShadButton(
                                      width: context.phone
                                          ? double.infinity
                                          : null,
                                      height: 48,
                                      leading: const Icon(
                                        LucideIcons.folderOpen,
                                        size: 17,
                                      ),
                                      enabled: !controller.busy,
                                      onPressed: () =>
                                          controller.pick(WorkspaceKind.folder),
                                      child: const Text('打开文件夹'),
                                    ),
                                    ShadButton.outline(
                                      width: context.phone
                                          ? double.infinity
                                          : null,
                                      height: 48,
                                      backgroundColor: c.surfaceElevated,
                                      hoverBackgroundColor: c.hoverBg,
                                      foregroundColor: c.textPrimary,
                                      hoverForegroundColor: c.textPrimary,
                                      leading: const Icon(
                                        LucideIcons.fileText,
                                        size: 17,
                                      ),
                                      enabled: !controller.busy,
                                      onPressed: () =>
                                          controller.pick(WorkspaceKind.file),
                                      child: const Text('打开单个文件'),
                                    ),
                                    ShadButton.outline(
                                      width: context.phone
                                          ? double.infinity
                                          : null,
                                      height: 48,
                                      backgroundColor: c.surfaceElevated,
                                      hoverBackgroundColor: c.hoverBg,
                                      foregroundColor: c.textPrimary,
                                      hoverForegroundColor: c.textPrimary,
                                      leading: const Icon(
                                        LucideIcons.folderGit2,
                                        size: 17,
                                      ),
                                      enabled: !controller.busy,
                                      onPressed: () => showGitHubOpenDialog(
                                        context,
                                        controller,
                                      ),
                                      child: const Text('从 GitHub 打开'),
                                    ),
                                  ])
                                    // Equal widths on wide screens, but let a
                                    // longer label grow instead of clipping.
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minWidth: context.phone ? 0 : 168,
                                      ),
                                      child: button,
                                    ),
                                ],
                              ),
                              if (controller.recent.isNotEmpty) ...[
                                const SizedBox(height: 32),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    '最近打开',
                                    style: uiText(c.textSecondary, size: 12.5),
                                  ),
                                ),
                                for (final record in controller.recent)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: _RecentCard(
                                      controller: controller,
                                      record: record,
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 12,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ReaderButton(
                        LucideIcons.settings,
                        '设置',
                        () => showSettings(context, controller),
                      ),
                      const AboutButton(),
                    ],
                  ),
                ),
                if (context.mac)
                  Positioned(
                    top: 0,
                    left: 76,
                    right: 0,
                    height: context.titleBarHeight,
                    child: GestureDetector(
                      key: const ValueKey('homeTitleBar'),
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: () =>
                          unawaited(WindowChrome.titleBarDoubleClick()),
                    ),
                  ),
                if (context.mac)
                  Positioned(
                    top: 0,
                    right: 8,
                    height: context.titleBarHeight,
                    child: const Center(child: PinWindowButton()),
                  ),
                if (controller.busy)
                  LinearProgressIndicator(
                    color: c.accent,
                    backgroundColor: c.border,
                    minHeight: 2,
                  ),
                ReaderStatus(controller),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.record, required this.controller});
  final WorkspaceRecord record;
  final ReaderController controller;

  String get _time {
    final elapsed = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(record.lastOpened),
    );
    if (elapsed.inMinutes < 1) return '刚刚';
    if (elapsed.inHours < 1) return '${elapsed.inMinutes} 分钟前';
    if (elapsed.inDays < 1) return '${elapsed.inHours} 小时前';
    return '${elapsed.inDays} 天前';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final gh = GitHubLocation.tryParse(
      record.location,
      isFile: !record.isFolder,
    );
    final location = gh != null
        ? gh.display
        : record.location.startsWith('content://')
        ? (Uri.parse(record.location).pathSegments.lastOrNull ??
                  record.location)
              .replaceFirst('primary:', '内部存储/')
        : record.location.replaceFirst(RegExp(r'^/Users/[^/]+/'), '~/');
    final parts = location.split('/');
    final short = parts.length > 4
        ? '…/${parts.skip(parts.length - 3).join('/')}'
        : location;
    final last = [
      record.lastTitle ?? record.lastDocument,
      record.lastSection,
    ].nonNulls.join(' · ');
    return ReaderRow(
      background: c.surfaceElevated,
      outlined: true,
      onTap: () => controller.openWorkspace(record),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: record.isFolder ? c.accentSoft : c.surfaceSubtle,
                borderRadius: BorderRadius.circular(ReaderRadii.control),
              ),
              child: Icon(
                !record.isFolder
                    ? LucideIcons.fileText
                    : gh != null
                    ? LucideIcons.folderGit2
                    : LucideIcons.folder,
                size: 18,
                color: record.isFolder ? c.accent : c.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.name,
                    style: uiText(c.textPrimary, weight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (last.isNotEmpty)
                    Text(
                      '上次读到：$last',
                      style: uiText(c.textSecondary, size: 12.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  const SizedBox(height: 3),
                  Text(
                    '$short · ${record.isFolder ? "${record.documentCount} 篇文档" : "单篇文档"} · $_time',
                    style: uiText(
                      c.textMuted,
                      size: 11.5,
                      weight: FontWeight.w400,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            ReaderButton(
              LucideIcons.x,
              '移除 ${record.name}',
              () => controller.removeRecent(record),
            ),
          ],
        ),
      ),
    );
  }
}
