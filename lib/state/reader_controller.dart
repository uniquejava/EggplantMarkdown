import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../domain/document_tree_builder.dart';
import '../domain/history_stack.dart';
import '../domain/link_resolver.dart';
import '../domain/models.dart';
import '../domain/natural_sort.dart';
import '../services/persistence_store.dart';
import '../services/workspace_fs.dart';

typedef _LoadedDocument = ({String path, String text, int modified});

/// The native view is optional. Its owner queues commands until the page is ready.
abstract interface class ReaderBridge {
  Future<ReadingState?> capture();
  Future<bool> scrollToHeading(String id);
  void find(String action, [String? query]);
}

class FindState {
  const FindState({
    this.isOpen = false,
    this.query = '',
    this.current = 0,
    this.total = 0,
  });
  final bool isOpen;
  final String query;
  final int current, total;
}

class ReaderController extends ChangeNotifier {
  ReaderController(
    this.store, {
    this.picker = WorkspaceFs.pick,
    this.openFs = WorkspaceFs.forRecord,
  }) : preferences = store.preferences,
       recent = store.recent;

  final PersistenceStore store;
  final Future<WorkspaceRecord?> Function(WorkspaceKind) picker;
  final WorkspaceFs Function(WorkspaceRecord) openFs;
  ReaderPreferences preferences;
  List<WorkspaceRecord> recent;
  WorkspaceRecord? workspace;
  WorkspaceFs? fs;
  ReaderBridge? bridge;
  final history = HistoryStack();
  String get relPath => history.current?.relPath ?? '';
  bool get isSource => history.current?.isSource == true;
  bool get atHome => workspace == null;
  String content = '', title = '', query = '', activeHeading = '';
  List<DocumentNode> tree = const [];
  List<DocumentNode> get filteredTree => filterTree(tree, query);
  Map<String, String?> _titles = {};
  List<HeadingItem> headings = const [];
  final scrollProgress = ValueNotifier<double>(0);
  double get progress => scrollProgress.value;
  bool barHidden = false, busy = false;
  FindState find = const FindState();
  int revision = 0;
  String? targetAnchor;
  int? _modified;
  String? message, actionLabel;
  VoidCallback? messageAction;
  Timer? _timer;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void status(String text, {String? label, VoidCallback? action}) {
    if (_disposed) return;
    _timer?.cancel();
    message = text;
    actionLabel = label;
    messageAction = action;
    if (action == null) {
      _timer = Timer(const Duration(seconds: 4), dismissStatus);
    }
    _notify();
  }

  void dismissStatus() {
    _timer?.cancel();
    message = actionLabel = null;
    messageAction = null;
    _notify();
  }

  Future<void> initialize({
    String initialPath = const String.fromEnvironment('INITIAL_PATH'),
  }) async {
    if (initialPath.isNotEmpty) {
      await openWorkspace(await IoWorkspaceFs.fromPath(initialPath));
    } else if (recent.isNotEmpty) {
      await openWorkspace(recent.first);
    }
  }

  Future<void> pick(WorkspaceKind kind, {String? continueLink}) async {
    try {
      final record = await picker(kind);
      if (record != null) {
        await openWorkspace(record, continueLink: continueLink);
      }
    } catch (_) {
      status('无法打开选择器，请检查文件访问权限。');
    }
  }

  Future<void> removeRecent(WorkspaceRecord record) async {
    await store.remove(record);
    recent = store.recent;
    _notify();
  }

  void _remember() {
    final w = workspace;
    if (w == null || isSource) return;
    final section = headings
        .where((item) => item.id == activeHeading)
        .firstOrNull
        ?.text;
    workspace = w.visited(relPath, title, _titles.length, section: section);
    unawaited(store.remember(workspace!));
    recent = store.recent;
  }

  Future<void> _navigate(
    Future<void> Function() task, {
    WorkspaceRecord? selecting,
  }) async {
    if (busy || _disposed) return;
    busy = true;
    dismissStatus();
    try {
      await task();
    } on FormatException {
      status('文件不是可读的 UTF-8 文本，无法打开。');
    } catch (_) {
      final record = selecting ?? workspace;
      status(
        '无法读取「${record?.name ?? relPath}」，文件可能已移动或授权已失效。',
        label: '重新选择',
        action: () => pick(record?.kind ?? WorkspaceKind.folder),
      );
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> openWorkspace(WorkspaceRecord record, {String? continueLink}) =>
      _navigate(() async {
        if (!record.isFolder && !isMarkdown(record.name)) {
          status('请选择 .md 或 .markdown 文件');
          return;
        }
        final source = openFs(record);
        try {
          await _openWorkspace(record, source, continueLink);
        } finally {
          if (!identical(fs, source)) await source.close();
        }
      }, selecting: record);

  Future<void> _openWorkspace(
    WorkspaceRecord record,
    WorkspaceFs source,
    String? continueLink,
  ) async {
    _LoadedDocument? loaded;
    final titles = <String, String?>{};
    if (!record.isFolder) {
      loaded = await _load(source, record.name);
      titles[record.name] = extractFirstH1(loaded.text);
    }
    final paths = record.isFolder
        ? await source.listMarkdownEntries()
        : const <String>[];
    final unreadable = <String>{};
    final matches = <String>[];
    for (final path in paths) {
      if (path.split('/').any(skipSegment)) continue;
      final String text;
      try {
        text = await _readText(source, path);
      } catch (_) {
        titles[path] = null;
        unreadable.add(path);
        continue;
      }
      titles[path] = extractFirstH1(text);
      if (continueLink != null &&
          p.posix.basename(path) == relPath &&
          text == content) {
        matches.add(path);
      }
    }
    final nodes = record.isFolder
        ? DocumentTreeBuilder().build(titles)
        : [
            DocumentNode(
              relPath: record.name,
              displayTitle: titles[record.name] ?? record.name,
            ),
          ];
    if (nodes.isEmpty) {
      status(
        '「${record.name}」中没有 Markdown 文档',
        label: '换个文件夹',
        action: () => pick(WorkspaceKind.folder),
      );
      return;
    }
    ResolvedLink? continuation;
    if (continueLink != null) {
      final direct = paths
          .where(
            (candidate) =>
                p.posix.join(record.location, candidate) == workspace?.location,
          )
          .firstOrNull;
      if (direct == null && matches.length != 1) {
        status(
          '请选择包含当前文章的教程根目录',
          label: '重新选择',
          action: () => pick(WorkspaceKind.folder, continueLink: continueLink),
        );
        return;
      }
      final path = direct ?? matches.single;
      loaded = await _load(source, path);
      continuation = await LinkResolver(source.exists)
          .resolve(path, continueLink);
    } else if (loaded == null) {
      final last =
          recent
              .where((w) => w.location == record.location)
              .firstOrNull
              ?.lastDocument ??
          record.lastDocument;
      final candidates = {
        if (last != null && titles.containsKey(last)) last,
        for (final node in documents(nodes)) node.relPath,
      };
      for (final path in candidates) {
        if (unreadable.contains(path)) continue;
        try {
          loaded = await _load(source, path);
          break;
        } catch (_) {
          // A document may have disappeared since the title scan.
          continue;
        }
      }
      if (loaded == null) {
        status(
          '「${record.name}」中没有可读取的 Markdown 文档，请检查权限和 UTF-8 编码。',
          label: '换个文件夹',
          action: () => pick(WorkspaceKind.folder),
        );
        return;
      }
    }
    final path = loaded.path;
    await capture();
    if (_disposed) return;
    final previous = fs;
    final state = continueLink == null
        ? store.readingState(record.location, path)
        : history.current?.state;
    workspace = record;
    fs = source;
    tree = nodes;
    _titles = titles;
    query = '';
    history.reset(HistoryEntry(path, state: state));
    _display(loaded);
    if (!identical(previous, source)) await previous?.close();
    if (continuation != null) {
      _saveState(state);
      await _follow(continuation, continueLink!);
    }
  }

  Future<void> home() => _navigate(_goHome);

  Future<void> _goHome() async {
    await capture();
    _remember();
    await fs?.close();
    history.clear();
    workspace = null;
    fs = null;
    content = '';
    tree = const [];
    _titles = {};
    revision++;
  }

  Future<String> _readText(WorkspaceFs source, String path) async {
    final text = await source.readTextFile(path);
    if (text.contains('\x00')) throw const FormatException('非文本文件');
    return text;
  }

  Future<_LoadedDocument> _load(WorkspaceFs source, String path) async {
    final modified = await source.getLastModified(path);
    final text = await _readText(source, path);
    return (path: path, text: text, modified: modified);
  }

  void _display(_LoadedDocument loaded, {String? anchor}) {
    content = loaded.text;
    _modified = loaded.modified;
    title = p.posix.basename(relPath);
    if (!isSource) {
      final h1 = extractFirstH1(content);
      if (_titles[relPath] != h1 || !_titles.containsKey(relPath)) {
        _titles[relPath] = h1;
        tree = DocumentTreeBuilder().build(_titles);
      }
      title =
          h1 ??
          documents(tree)
              .where((n) => n.relPath == relPath)
              .firstOrNull
              ?.displayTitle ??
          title;
    }
    targetAnchor = anchor;
    headings = const [];
    activeHeading = anchor ?? history.current?.state?.anchorHeadingId ?? '';
    scrollProgress.value = anchor == null
        ? history.current?.state?.scrollRatio ?? 0
        : 0;
    find = const FindState();
    barHidden = false;
    revision++;
    _remember();
  }

  void filter(String value) {
    query = value;
    _notify();
  }

  void _saveState(ReadingState? state) {
    if (state == null || atHome) return;
    history.updateState(state);
    unawaited(store.saveReadingState(workspace!.location, relPath, state));
    if (!isSource && headings.isNotEmpty) _remember();
  }

  Future<void> capture() async {
    final before = revision;
    final state = await bridge?.capture();
    if (before == revision && !_disposed) _saveState(state);
  }

  Future<void> openDocument(String path) => _navigate(() => _visit(path));

  Future<void> _visit(
    String path, {
    bool source = false,
    String? anchor,
  }) async {
    final _LoadedDocument loaded;
    try {
      loaded = await _load(fs!, path);
    } catch (_) {
      status('无法读取「$path」，请检查文件权限和 UTF-8 编码。');
      return;
    }
    await capture();
    final saved = store.readingState(workspace!.location, path);
    history.push(HistoryEntry(path, isSource: source, state: saved));
    _display(loaded, anchor: anchor);
  }

  Future<void> back() => _move(false);
  Future<void> forward() => _move(true);
  Future<void> _move(bool forward) => _navigate(() async {
    while (true) {
      final visit = forward ? history.next : history.previous;
      if (visit == null) {
        if (isSource && !forward) await _goHome();
        return;
      }
      final _LoadedDocument loaded;
      try {
        loaded = await _load(fs!, visit.relPath);
      } catch (_) {
        if (!isSource) rethrow;
        history.discardAdjacent(forward: forward);
        if (forward && !history.canGoForward) forward = false;
        continue;
      }
      await capture();
      forward ? history.forward() : history.back();
      _display(loaded);
      return;
    }
  });

  Future<void> jump(String id) => _navigate(() async {
    await capture();
    if (await bridge?.scrollToHeading(id) == false) {
      status('未找到文内标题：$id');
      return;
    }
    final state = ReadingState(
      anchorHeadingId: id,
      openDetailsIndexes: history.current!.state?.openDetailsIndexes ?? [],
    );
    history.push(HistoryEntry(relPath, state: state));
    activeHeading = id;
    barHidden = false;
  });

  Future<void> openLink(String href) async {
    if (atHome || busy) return;
    final before = revision;
    try {
      final target = await LinkResolver(
        fs!.exists,
        kind: workspace!.kind,
      ).resolve(relPath, href);
      if (revision != before) return;
      if (target.kind == LinkKind.anchor) {
        await jump(target.anchor!);
      } else if (target.kind == LinkKind.external) {
        if (!await launchUrl(
          target.url!,
          mode: LaunchMode.externalApplication,
        )) {
          status('无法打开：$href');
        }
      } else {
        await _navigate(() => _follow(target, href));
      }
    } catch (_) {
      status('无法打开链接：$href');
    }
  }

  Future<void> _follow(ResolvedLink target, String href) async {
    switch (target.kind) {
      case LinkKind.source:
      case LinkKind.markdown:
        await _visit(
          target.relPath!,
          source: target.kind == LinkKind.source,
          anchor: target.anchor,
        );
      case LinkKind.requiresFolderScope:
        status(
          target.reason!,
          label: '打开文件夹',
          action: () => pick(WorkspaceKind.folder, continueLink: href),
        );
      case LinkKind.invalidLink:
        status(target.reason!);
      case LinkKind.anchor:
      case LinkKind.external:
        break;
    }
  }

  Future<void> checkCurrentFileUpdated() async {
    if (atHome || busy) return;
    final before = revision;
    final source = fs!;
    final path = relPath;
    try {
      final modified = await source.getLastModified(path);
      if (before != revision ||
          busy ||
          (modified == _modified && modified != 0)) {
        return;
      }
      final loaded = await _load(source, path);
      if (before != revision || busy) return;
      _modified = loaded.modified;
      if (loaded.text == content) return;
      await capture();
      if (before != revision || busy) return;
      _display(loaded);
      status('文件已更新，已刷新正文');
    } catch (_) {
      if (before == revision) {
        status(
          '文件已移动或授权已失效，仍显示上次读取的内容。',
          label: '重新选择',
          action: () => pick(workspace!.kind),
        );
      }
    }
  }

  void setPreferences(ReaderPreferences value) {
    preferences = value;
    unawaited(store.savePreferences(value));
    _notify();
  }

  void adjustSize(double width, int delta) => setPreferences(
    preferences.copyWith(
      fontSize: preferences.effectiveFontSize(width) + delta,
    ),
  );
  void resetSize() => setPreferences(preferences.copyWith(resetSize: true));

  void openFind() {
    if (!find.isOpen) find = const FindState(isOpen: true);
    barHidden = false;
    _notify();
  }

  void search(String value) {
    find = FindState(isOpen: true, query: value);
    bridge?.find('findInPage', value);
    _notify();
  }

  void nextMatch({bool previous = false}) =>
      bridge?.find(previous ? 'findPrev' : 'findNext');

  void closeFind() {
    find = const FindState();
    bridge?.find('clearFind');
    _notify();
  }

  void handleMessage(Json event) {
    if (atHome || _disposed) return;
    switch (event['type']) {
      case 'headings':
        headings = (event['headings'] as List)
            .cast<Json>()
            .map(HeadingItem.fromJson)
            .toList();
      case 'activeHeading':
        activeHeading = event['id'];
      case 'scroll':
        // Repaint just the hairline on ordinary scroll frames.
        scrollProgress.value = (event['progress'] as num).toDouble().clamp(
          0,
          1,
        );
        final wasHidden = barHidden;
        if (event['direction'] == 'up' || event['y'] <= 0) {
          barHidden = false;
        } else if (event['direction'] == 'down' &&
            event['y'] > 72 &&
            !find.isOpen) {
          barHidden = true;
        }
        if (wasHidden == barHidden) return;
      case 'bodyTap':
        barHidden = false;
      case 'findResult':
        if (find.isOpen) {
          find = FindState(
            isOpen: true,
            query: find.query,
            current: event['current'],
            total: event['total'],
          );
        }
      case 'readingState':
        targetAnchor = null;
        _saveState(ReadingState.fromJson(event['state']));
        return;
      case 'linkTap':
        unawaited(openLink(event['href']));
        return;
      case 'copyText':
        unawaited(Clipboard.setData(ClipboardData(text: event['text'])));
        return;
      case 'missingAnchor':
        status('未找到文内标题：${event['id']}');
        return;
      default:
        return;
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(fs?.close());
    scrollProgress.dispose();
    _timer?.cancel();
    super.dispose();
  }
}
