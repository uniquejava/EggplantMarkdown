import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../domain/models.dart';
import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';
import 'reader_controls.dart';

class DirectoryPanel extends StatefulWidget {
  const DirectoryPanel({
    super.key,
    required this.controller,
    this.close,
    this.onGitHub,
  });
  final ReaderController controller;
  final VoidCallback? close;

  /// Opens the repository panel for GitHub workspaces.
  final VoidCallback? onGitHub;
  @override
  State<DirectoryPanel> createState() => _DirectoryPanelState();
}

class _DirectoryPanelState extends State<DirectoryPanel> {
  ReaderController get reader => widget.controller;
  late final _input = TextEditingController(text: reader.query);
  final _collapsed = <String>{};
  final _list = ScrollController();
  final _menuHandle = ReaderContextMenuHandle();
  String? _selectedPath;
  String? _contextPath;

  @override
  void dispose() {
    _menuHandle.dismiss();
    _input.dispose();
    _list.dispose();
    super.dispose();
  }

  void _clear() {
    _input.clear();
    reader.filter('');
  }

  void _refresh() {
    widget.close?.call();
    unawaited(reader.refreshWorkspace());
  }

  Iterable<(DocumentNode, int)> _visible(
    List<DocumentNode> nodes, [
    int depth = 0,
  ]) sync* {
    for (final node in nodes) {
      yield (node, depth);
      if (reader.query.isNotEmpty || !_collapsed.contains(node.relPath)) {
        yield* _visible(node.children, depth + 1);
      }
    }
  }

  Widget _highlight(String label, TextStyle style) {
    final query = reader.query.trim().toLowerCase();
    final start = label.toLowerCase().indexOf(query);
    if (start < 0 || query.isEmpty || start + query.length > label.length) {
      return Text(
        label,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: label.substring(0, start)),
          TextSpan(
            text: label.substring(start, start + query.length),
            style: TextStyle(
              backgroundColor: context.readerColors.searchMatch,
              color: context.readerColors.textPrimary,
            ),
          ),
          TextSpan(text: label.substring(start + query.length)),
        ],
      ),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Future<void> _showNodeMenu(DocumentNode node, Offset globalPosition) async {
    final entries = <ReaderContextMenuEntry>[];
    if (reader.canRevealInFileManager) {
      entries.add(
        ReaderContextMenuAction(
          icon: LucideIcons.folderOpen,
          label: Theme.of(context).platform == TargetPlatform.windows
              ? '在文件资源管理器中显示'
              : '在访达中显示',
          onSelected: () {
            widget.close?.call();
            unawaited(reader.revealNodeInFileManager(node));
          },
        ),
      );
    }
    if (reader.canCopyLocalPath) {
      entries.add(
        ReaderContextMenuAction(
          icon: LucideIcons.copy,
          label: '复制路径',
          onSelected: () {
            widget.close?.call();
            unawaited(reader.copyNodeLocalPath(node));
          },
        ),
      );
    }
    if (reader.isGitHub) {
      entries.add(
        ReaderContextMenuAction(
          icon: LucideIcons.externalLink,
          label: '在 GitHub 中打开',
          onSelected: () {
            widget.close?.call();
            unawaited(reader.openNodeOnGitHub(node));
          },
        ),
      );
      entries.add(
        ReaderContextMenuAction(
          icon: LucideIcons.link,
          label: '复制 GitHub 链接',
          onSelected: () {
            widget.close?.call();
            unawaited(reader.copyNodeGitHubUrl(node));
          },
        ),
      );
    }
    entries.add(
      ReaderContextMenuAction(
        icon: LucideIcons.fileCode,
        label: '复制相对路径',
        onSelected: () {
          widget.close?.call();
          unawaited(reader.copyNodeRelativePath(node));
        },
      ),
    );
    entries.add(const ReaderContextMenuDivider());
    entries.add(
      ReaderContextMenuAction(
        icon: LucideIcons.refreshCw,
        label: '刷新',
        enabled: !reader.busy,
        onSelected: _refresh,
      ),
    );

    setState(() => _contextPath = node.relPath);
    try {
      await showReaderContextMenu(
        context,
        globalPosition: globalPosition,
        entries: entries,
        handle: _menuHandle,
      );
    } finally {
      if (mounted && _contextPath == node.relPath) {
        setState(() => _contextPath = null);
      }
    }
  }

  Future<void> _showPanelMenu(Offset globalPosition) async {
    await showReaderContextMenu(
      context,
      globalPosition: globalPosition,
      entries: [
        ReaderContextMenuAction(
          icon: LucideIcons.refreshCw,
          label: '刷新',
          enabled: !reader.busy,
          onSelected: _refresh,
        ),
      ],
      handle: _menuHandle,
    );
  }

  Widget _row(DocumentNode node, int depth) {
    final c = context.readerColors;
    final selected = node.relPath == reader.relPath;
    final number = node.chapterNumber;
    final label = number == null
        ? node.displayTitle
        : node.displayTitle.replaceFirst(RegExp(r'^\d+[\s·._、-]+'), '');
    final completed = !node.isDirectory && reader.isCompleted(node.relPath);
    return ReaderRow(
      key: ValueKey('${reader.workspace!.location}:${node.relPath}'),
      selected: selected,
      contextActive: _contextPath == node.relPath,
      onSecondaryTapUp: (details) =>
          unawaited(_showNodeMenu(node, details.globalPosition)),
      onLongPressStart: context.touch
          ? (details) => unawaited(_showNodeMenu(node, details.globalPosition))
          : null,
      onTap: () {
        if (node.isDirectory) {
          setState(() {
            if (!_collapsed.add(node.relPath)) _collapsed.remove(node.relPath);
          });
        } else {
          widget.close?.call();
          reader.openDocument(node.relPath);
        }
      },
      child: SizedBox(
        height: context.touch ? 48 : 38,
        child: Padding(
          padding: EdgeInsets.only(
            left: 10 + depth.clamp(0, 6) * 13.0,
            right: node.isDirectory ? 10 : (context.touch ? 0 : 2),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: node.isDirectory
                    ? RotatedBox(
                        quarterTurns:
                            _collapsed.contains(node.relPath) &&
                                reader.query.isEmpty
                            ? 0
                            : 1,
                        child: Icon(
                          LucideIcons.chevronRight,
                          size: 14,
                          color: c.textMuted,
                        ),
                      )
                    : number != null
                    ? _highlight(
                        number,
                        ReaderTypography.mono(
                          selected ? c.accent : c.textMuted,
                          size: 11.5,
                        ),
                      )
                    : Icon(
                        node.relPath.toLowerCase() == 'readme.md'
                            ? LucideIcons.house
                            : LucideIcons.fileText,
                        size: 14,
                        color: selected ? c.accent : c.textMuted,
                      ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _highlight(
                  label,
                  uiText(
                    selected ? c.textPrimary : c.textSecondary,
                    weight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (!node.isDirectory)
                _DocumentCompletionMark(
                  label: label,
                  completed: completed,
                  selected: selected,
                  onToggle: () => reader.toggleCompleted(node.relPath),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final gh = reader.gitHub;
    final changed = _selectedPath != reader.relPath;
    if (changed) {
      _selectedPath = reader.relPath;
      _collapsed.removeWhere((path) => reader.relPath.startsWith('$path/'));
    }
    final items = _visible(reader.filteredTree).toList();
    final extent = context.touch ? 48.0 : 38.0;
    if (changed) {
      final index = items.indexWhere(
        (item) => item.$1.relPath == _selectedPath,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_list.hasClients || index < 0) return;
        final pos = _list.position;
        final top = 4 + index * extent;
        if (top < pos.pixels ||
            top + extent > pos.pixels + pos.viewportDimension) {
          _list.jumpTo(
            (top - pos.viewportDimension / 2).clamp(0, pos.maxScrollExtent),
          );
        }
      });
    }
    return ColoredBox(
      color: c.sidebarBg,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
            child: Row(
              children: [
                Icon(
                  gh == null ? LucideIcons.folder : LucideIcons.folderGit2,
                  size: 16,
                  color: c.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    reader.workspace!.name,
                    style: uiText(c.textPrimary, weight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ReaderButton(
                  LucideIcons.refreshCw,
                  '刷新',
                  reader.busy ? null : _refresh,
                ),
                ReaderButton(LucideIcons.folderSync, '切换工作区', () {
                  widget.close?.call();
                  reader.home();
                }),
              ],
            ),
          ),
          if (gh != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: ReaderRow(
                background: c.surfaceSubtle,
                onTap: () {
                  widget.close?.call();
                  widget.onGitHub?.call();
                },
                child: SizedBox(
                  height: context.touch ? 40 : 30,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.gitBranch,
                          size: 13,
                          color: c.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            gh.ref,
                            style: uiText(c.textSecondary, size: 12.5),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (reader.gitHubCommit != null) ...[
                          Text('  ·  ', style: uiText(c.textMuted, size: 12.5)),
                          Text(
                            reader.gitHubCommit!,
                            style: ReaderTypography.mono(
                              c.textMuted,
                              size: 11.5,
                            ),
                          ),
                        ],
                        const Spacer(),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 13,
                          color: c.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: context.touch ? 48 : 34),
              child: Stack(
                alignment: Alignment.centerRight,
                children: [
                  ShadInput(
                    controller: _input,
                    placeholder: const Text(
                      '筛选章节或文档…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    padding: EdgeInsets.fromLTRB(
                      10,
                      context.touch ? 15 : 7,
                      reader.query.isEmpty
                          ? 10
                          : context.touch
                          ? 48
                          : 32,
                      context.touch ? 15 : 7,
                    ),
                    onChanged: reader.filter,
                    leading: Icon(
                      LucideIcons.search,
                      size: 14,
                      color: c.textMuted,
                    ),
                  ),
                  if (reader.query.isNotEmpty)
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: ReaderButton(LucideIcons.x, '清除筛选', _clear),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onSecondaryTapUp: (details) =>
                  unawaited(_showPanelMenu(details.globalPosition)),
              child: items.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '没有匹配的文档',
                              style: uiText(c.textSecondary, size: 13),
                            ),
                            ShadButton.ghost(
                              onPressed: _clear,
                              height: 48,
                              foregroundColor: c.accent,
                              child: const Text('清除筛选'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _list,
                      itemExtent: extent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      itemCount: items.length,
                      itemBuilder: (_, i) => _row(items[i].$1, items[i].$2),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentCompletionMark extends StatefulWidget {
  const _DocumentCompletionMark({
    required this.label,
    required this.completed,
    required this.selected,
    required this.onToggle,
  });

  final String label;
  final bool completed;
  final bool selected;
  final VoidCallback onToggle;

  @override
  State<_DocumentCompletionMark> createState() =>
      _DocumentCompletionMarkState();
}

class _DocumentCompletionMarkState extends State<_DocumentCompletionMark> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final touch = context.touch;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final active = _hovered || _pressed;
    final diameter = touch ? 18.0 : 16.0;
    final iconSize = touch ? 12.0 : 10.5;

    final Color borderColor;
    final Color fillColor;
    if (widget.completed) {
      borderColor = _focused
          ? c.accent
          : c.success.withValues(alpha: active ? 1.0 : (dark ? 0.82 : 0.88));
      fillColor = c.success.withValues(
        alpha: active ? (dark ? 0.22 : 0.18) : (dark ? 0.14 : 0.12),
      );
    } else {
      borderColor = _focused
          ? c.accent
          : active
          ? c.textSecondary
          : c.textMuted.withValues(
              alpha: dark
                  ? (widget.selected ? 0.62 : 0.40)
                  : (widget.selected ? 0.58 : 0.44),
            );
      fillColor = active
          ? c.surfaceSubtle.withValues(alpha: 0.7)
          : Colors.transparent;
    }

    final showPreview = !widget.completed && active;
    final checkColor = widget.completed
        ? c.success
        : c.textMuted.withValues(alpha: 0.55);

    final control = Semantics(
      container: true,
      button: true,
      checked: widget.completed,
      excludeSemantics: true,
      onTap: widget.onToggle,
      label: widget.completed
          ? '取消已读 ${widget.label}'
          : '标记已读 ${widget.label}',
      child: FocusableActionDetector(
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onToggle();
              return null;
            },
          ),
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onToggle,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            child: SizedBox(
              width: touch ? 48 : 32,
              height: touch ? 48 : 38,
              child: Center(
                child: AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  width: diameter,
                  height: diameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: fillColor,
                    border: Border.all(
                      color: borderColor,
                      width: _focused ? 1.5 : 1.35,
                    ),
                  ),
                  child: Center(
                    child: AnimatedOpacity(
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      opacity: widget.completed || showPreview ? 1 : 0,
                      child: AnimatedScale(
                        duration: duration,
                        curve: Curves.easeOutBack,
                        scale: widget.completed
                            ? 1.0
                            : (showPreview ? 0.9 : 0.55),
                        child: Icon(
                          LucideIcons.check,
                          size: iconSize,
                          color: checkColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (touch) return control;
    return ShadTooltip(
      waitDuration: const Duration(milliseconds: 500),
      hoverStrategies: const ShadHoverStrategies(),
      builder: (_) => Text(
        widget.completed ? '已读完（点击取消）' : '标记为已读',
        style: uiText(c.textPrimary, size: 12),
      ),
      child: control,
    );
  }
}
