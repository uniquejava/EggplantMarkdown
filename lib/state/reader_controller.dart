import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../domain/document_tree_builder.dart';
import '../domain/history_stack.dart';
import '../domain/link_resolver.dart';
import '../domain/models.dart';
import '../domain/natural_sort.dart';
import '../services/github_api.dart';
import '../services/github_cache.dart';
import '../services/github_token_store.dart';
import '../services/persistence_store.dart';
import '../services/workspace_fs.dart';

export '../services/github_location.dart' show GitHubLocation;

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
    WorkspaceFs Function(WorkspaceRecord)? openFs,
    Future<bool> Function(String path)? revealFile,
    Future<bool> Function(Uri url)? launchExternalUrl,
    GitHubTokenStore? tokenStore,
    http.Client? httpClient,
    GitHubCache? gitHubCache,
  }) : preferences = store.preferences,
       recent = store.recent,
       _revealFile = revealFile ?? WorkspaceFs.revealInFileManager,
       _launchExternalUrl =
           launchExternalUrl ??
           ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication)),
       _tokenStore = tokenStore ?? const SecureGitHubTokenStore(),
       _api = GitHubApi(client: httpClient),
       _cache = gitHubCache ?? GitHubCache() {
    this.openFs =
        openFs ??
        (record) =>
            WorkspaceFs.forRecord(record, gitHubApi: _api, gitHubCache: _cache);
  }

  final PersistenceStore store;
  final Future<WorkspaceRecord?> Function(WorkspaceKind) picker;
  late final WorkspaceFs Function(WorkspaceRecord) openFs;
  final Future<bool> Function(String path) _revealFile;
  final Future<bool> Function(Uri url) _launchExternalUrl;
  final GitHubTokenStore _tokenStore;
  final GitHubApi _api;
  final GitHubCache _cache;
  int _tokenSequence = 0;
  Future<void> _savingToken = Future.value();
  Future<void> Function()? _pendingOpen;
  bool get hasPendingGitHubRetry => _pendingOpen != null;
  String? lastGitHubDraft;
  String? lastGitHubError;
  final tokenRequest = ValueNotifier<int>(0);
  bool hasGitHubToken = false;
  String? gitHubLogin;
  GitHubWorkspaceFs? get _githubFs =>
      fs is GitHubWorkspaceFs ? fs as GitHubWorkspaceFs : null;
  bool get isGitHub => _githubFs != null;
  GitHubLocation? get gitHub => _githubFs?.location;
  String? get gitHubCommit {
    final sha = _githubFs?.commit;
    return sha != null && sha.length > 7 ? sha.substring(0, 7) : sha;
  }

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
  Set<String> _completed = {};
  bool _atBottom = false;
  bool _suppressBottomUntilLeave = false;
  Set<String> get completedDocuments => Set.unmodifiable(_completed);
  bool isCompleted(String path) => _completed.contains(path);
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
    lastGitHubError = null;
    message = actionLabel = null;
    messageAction = null;
    _notify();
  }

  Future<void> initialize({
    String initialPath = const String.fromEnvironment('INITIAL_PATH'),
  }) async {
    final sequence = _tokenSequence;
    try {
      final token = await _tokenStore.read();
      if (sequence == _tokenSequence) _api.token = token;
    } on MissingPluginException {
      // Local workspaces also run in tests without platform plugins.
    } on PlatformException {
      // A locked Keychain must not block local or anonymous reading.
    }
    if (_disposed) return;
    hasGitHubToken = _api.hasToken;
    gitHubLogin = hasGitHubToken ? store.gitHubLogin : null;
    _notify();
    if (initialPath.isNotEmpty) {
      await openWorkspace(await IoWorkspaceFs.fromPath(initialPath));
    } else if (preferences.resumeOnStartup && recent.isNotEmpty) {
      await openWorkspace(recent.first);
    }
  }

  void saveGitHubDraft(String value) {
    final draft = value.trim();
    lastGitHubDraft = draft.isEmpty ? null : draft;
  }

  void clearGitHubDraft() => lastGitHubDraft = null;

  void cancelGitHubTokenRequest() => _pendingOpen = null;

  Future<bool> setGitHubToken(String? token) async {
    final sequence = ++_tokenSequence;
    final value = token?.trim();
    final next = value == null || value.isEmpty ? null : value;
    final String? login;
    try {
      login = next == null ? null : await _api.validate(next);
    } on Exception {
      return false;
    }
    // Validations may overlap. Once a write starts, keep both stores and the
    // active credentials in order before allowing another write.
    if (sequence != _tokenSequence || _disposed) return false;
    final previous = _savingToken;
    final done = Completer<void>();
    _savingToken = done.future;
    final Future<void> Function()? retry;
    try {
      await previous;
      if (sequence != _tokenSequence || _disposed) return false;
      await _tokenStore.write(next);
      await store.saveGitHubLogin(login);
      final clearPrivateData =
          next == null ||
          (hasGitHubToken && (gitHubLogin == null || gitHubLogin != login));
      _api.token = next;
      hasGitHubToken = _api.hasToken;
      gitHubLogin = login;
      retry = _pendingOpen;
      cancelGitHubTokenRequest();
      if (clearPrivateData) {
        final cleared = _cache.clear();
        // A pending open or refresh must not block credential revocation.
        if (isGitHub) await (busy ? _goHome() : home());
        await cleared;
      }
    } on Exception {
      return false;
    } finally {
      done.complete();
    }
    if (sequence != _tokenSequence || _disposed) return false;
    if (login == null) {
      status('已移除 GitHub Token');
    } else {
      if (retry != null) await retry();
      if (sequence != _tokenSequence) return false;
      if (retry == null || message == null) status('已连接 GitHub 账号 $login');
    }
    return true;
  }

  static const _expiredToken = 'GitHub Token 已失效，请重新填写';
  static const _truncatedTree = '仓库文件过多，目录可能不完整';
  static String _missingGitHubPath(bool truncated) =>
      truncated ? _truncatedTree : '仓库中找不到该文件';

  void _gitHubError(
    GitHubException error, {
    Future<void> Function()? retry,
    bool refreshing = false,
  }) {
    final text = switch (error) {
      GitHubUrlError() => '无法识别的 GitHub 地址，请粘贴仓库、目录或 .md 文件链接',
      GitHubAuthRequired() => '仓库不存在或需要授权访问',
      GitHubTokenInvalid() => _expiredToken,
      GitHubNotFound() => '找不到该仓库、分支或文件，或 Token 未授权访问此仓库',
      GitHubPathNotFound(:final truncated) => _missingGitHubPath(truncated),
      GitHubRateLimited() =>
        'GitHub 请求过于频繁，请稍后再试${hasGitHubToken ? "" : "，或填写 Token 提高额度"}',
      GitHubNetworkError() =>
        refreshing ? '刷新失败，仍显示上次读取的内容' : '无法连接 GitHub，请检查网络',
    };
    lastGitHubError = text;
    if (error is GitHubUrlError ||
        error is GitHubPathNotFound ||
        error is GitHubNetworkError ||
        (error is GitHubRateLimited && hasGitHubToken)) {
      status(text);
      return;
    }
    _pendingOpen = retry;
    _promptForToken(text);
  }

  void _promptForToken(String text) {
    status(
      text,
      label: '填写 Token',
      action: () {
        if (!_disposed) tokenRequest.value++;
      },
    );
  }

  Future<bool> openGitHub(String url) async {
    final before = revision;
    await _navigate(() async {
      final source = await GitHubWorkspaceFs.fromUrl(
        GitHubUrl.parse(url),
        _api,
        _cache,
      );
      await _openRecord(source.record, source: source);
    }, retryGitHub: () => openGitHub(url));
    final opened = revision != before && isGitHub;
    if (opened) clearGitHubDraft();
    return opened;
  }

  /// Propagate GitHub errors to the branch picker. A result or failure for
  /// a workspace that is no longer current becomes an empty list.
  Future<List<String>> listGitHubBranches() async {
    final source = _githubFs;
    if (source == null) return [];
    try {
      final names = await source.branches();
      return identical(source, fs) ? names : [];
    } on GitHubRequestCancelled {
      return [];
    } on GitHubException {
      if (!identical(source, fs)) return [];
      rethrow;
    }
  }

  Future<void> switchGitHubBranch(String ref) {
    // Switching accounts closes the old workspace before an auth retry.
    final location = gitHub;
    final path = relPath;
    Future<void> openBranch() => _navigate(() async {
      if (location == null || location.ref == ref) return;
      await _openRecord(location.withRef(ref).toRecord(), preferredPath: path);
    }, retryGitHub: openBranch);

    return openBranch();
  }

  Future<void> refreshGitHub() => _navigate(() async {
    final source = _githubFs;
    if (source == null) return;
    final changed = await source.refresh(
      reload: () => _openWorkspace(
        workspace!,
        source,
        null,
        preferredPath: relPath,
        refreshing: true,
      ),
    );
    if (changed && source.truncated) {
      status(_truncatedTree);
    } else {
      status(changed ? '已更新到最新提交 $gitHubCommit' : '已是最新提交');
    }
  }, refreshing: true);

  Future<void> refreshWorkspace() {
    if (atHome) return Future<void>.value();
    if (isGitHub) return refreshGitHub();
    return _navigate(() async {
      final current = workspace;
      final source = fs;
      if (current == null || source == null) return;
      final beforeRevision = revision;
      await _openWorkspace(
        current,
        source,
        null,
        preferredPath: relPath,
        refreshing: true,
      );
      if (revision != beforeRevision && message == null) {
        status(current.isFolder ? '已刷新目录和文档' : '已刷新文档');
      }
    }, refreshing: true);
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
    Future<void> Function()? retryGitHub,
    bool refreshing = false,
  }) async {
    cancelGitHubTokenRequest();
    if (busy || _disposed) return;
    busy = true;
    dismissStatus();
    final generation = _api.tokenGeneration;
    final previous = _githubFs;
    final wasAnonymous = previous?.anonymousFallback == true;
    final record = selecting ?? workspace;
    final navigatingGitHub =
        retryGitHub != null || record?.location.startsWith('github://') == true;
    try {
      await task();
      if (_githubFs?.anonymousFallback == true &&
          (previous != fs || !wasAnonymous)) {
        _promptForToken(_expiredToken);
      }
    } on GitHubRequestCancelled {
      // The credential change owns the status and navigation now.
    } on GitHubException catch (error) {
      if (generation != _api.tokenGeneration) return;
      _gitHubError(error, retry: retryGitHub, refreshing: refreshing);
    } on FormatException {
      if (generation != _api.tokenGeneration) return;
      const text = '文件不是可读的 UTF-8 文本，无法打开。';
      if (navigatingGitHub) lastGitHubError = text;
      status(text);
    } catch (_) {
      if (generation != _api.tokenGeneration) return;
      if (navigatingGitHub) {
        _gitHubError(const GitHubNetworkError(), refreshing: refreshing);
        return;
      }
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
      _navigate(
        () => _openRecord(record, continueLink: continueLink),
        selecting: record,
        retryGitHub: record.location.startsWith('github://')
            ? () => openWorkspace(record, continueLink: continueLink)
            : null,
      );

  Future<void> _openRecord(
    WorkspaceRecord record, {
    WorkspaceFs? source,
    String? continueLink,
    String? preferredPath,
  }) async {
    if (!record.isFolder && !isMarkdown(record.name)) {
      status('请选择 .md 或 .markdown 文件');
      return;
    }
    source ??= openFs(record);
    try {
      if (source is GitHubWorkspaceFs) await source.initialize();
      await _openWorkspace(
        record,
        source,
        continueLink,
        preferredPath: preferredPath,
      );
      if (source is GitHubWorkspaceFs && source.truncated) {
        status(_truncatedTree);
      }
    } finally {
      if (!identical(fs, source)) await source.close();
    }
  }

  Future<void> _scanGitHubTitles(
    GitHubWorkspaceFs source,
    Map<String, String?> titles,
    _LoadedDocument initial,
  ) async {
    if (titles.containsKey(initial.path)) {
      titles[initial.path] = extractFirstH1(initial.text);
    }
    // Workers take the next path synchronously, then yield during the read.
    final paths = titles.keys.take(300).iterator;
    Future<void> worker() async {
      while (paths.moveNext()) {
        final path = paths.current;
        if (path == initial.path) continue;
        try {
          final text = await _readText(
            source,
            path,
            cachedOnly: source.offline,
          );
          titles[path] = extractFirstH1(text);
        } on GitHubRequestCancelled {
          rethrow;
        } catch (_) {
          // A missing title keeps the filename until the document is opened.
        }
      }
    }

    await Future.wait(List.generate(8, (_) => worker()));
  }

  Future<void> _openWorkspace(
    WorkspaceRecord record,
    WorkspaceFs source,
    String? continueLink, {
    String? preferredPath,
    bool refreshing = false,
  }) async {
    final generation = _api.tokenGeneration;
    _LoadedDocument? loaded;
    final titles = <String, String?>{};
    final offline = source is GitHubWorkspaceFs && source.offline;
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
      if (source is GitHubWorkspaceFs) {
        titles[path] = null;
        if (continueLink == null || p.posix.basename(path) != relPath) continue;
      }
      final String text;
      try {
        text = await _readText(source, path, cachedOnly: offline);
      } on GitHubRequestCancelled {
        rethrow;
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
    var nodes = record.isFolder
        ? DocumentTreeBuilder().build(titles)
        : [
            DocumentNode(
              relPath: record.name,
              displayTitle: titles[record.name] ?? record.name,
            ),
          ];
    if (nodes.isEmpty) {
      if (source is GitHubWorkspaceFs && (refreshing || source.truncated)) {
        throw GitHubPathNotFound(truncated: source.truncated);
      }
      final text = '「${record.name}」中没有 Markdown 文档';
      if (source is GitHubWorkspaceFs) lastGitHubError = text;
      status(
        text,
        label: source is GitHubWorkspaceFs ? null : '换个文件夹',
        action: source is GitHubWorkspaceFs
            ? null
            : () => pick(WorkspaceKind.folder),
      );
      return;
    }
    ResolvedLink? continuation;
    if (continueLink != null) {
      final original = workspace?.location;
      final direct = paths.where((candidate) {
        if (original == null) return false;
        if (source is IoWorkspaceFs) {
          // Document IDs use '/', even when the picker returns a Windows path.
          return p.equals(p.join(record.location, candidate), original);
        }
        return p.posix.join(record.location, candidate) == original;
      }).firstOrNull;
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
      continuation = await _links(source).resolve(path, continueLink);
    } else if (loaded == null &&
        preferredPath != null &&
        (isSource || (refreshing && !titles.containsKey(preferredPath))) &&
        await source.exists(preferredPath)) {
      try {
        loaded = await _load(source, preferredPath, cachedOnly: offline);
      } on GitHubRequestCancelled {
        rethrow;
      } on GitHubNetworkError {
        if (!offline) rethrow;
      } on GitHubException {
        rethrow;
      } catch (_) {
        if (source is GitHubWorkspaceFs && !offline) rethrow;
        // Fall back to indexed documents if the current file became unreadable.
      }
    }
    if (loaded == null) {
      final last =
          preferredPath ??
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
          loaded = await _load(source, path, cachedOnly: offline);
          break;
        } on GitHubRequestCancelled {
          rethrow;
        } on GitHubNetworkError {
          if (!offline) rethrow;
        } on GitHubException {
          rethrow;
        } catch (_) {
          if (source is GitHubWorkspaceFs && !offline) rethrow;
          // A document may have disappeared since the title scan.
          continue;
        }
      }
      if (loaded == null) {
        if (offline) throw const GitHubNetworkError();
        if (source is GitHubWorkspaceFs) throw const FormatException();
        status(
          '「${record.name}」中没有可读取的 Markdown 文档，请检查权限和 UTF-8 编码。',
          label: '换个文件夹',
          action: () => pick(WorkspaceKind.folder),
        );
        return;
      }
    }
    if (source is GitHubWorkspaceFs && record.isFolder) {
      await _scanGitHubTitles(source, titles, loaded);
      nodes = DocumentTreeBuilder().build(titles);
    }
    final path = loaded.path;
    await capture();
    if (_disposed) return;
    if (source is GitHubWorkspaceFs && generation != _api.tokenGeneration) {
      throw const GitHubRequestCancelled();
    }
    final previous = fs;
    final state = continueLink == null
        ? store.readingState(record.location, path)
        : history.current?.state;
    workspace = record;
    _completed = store.completedDocuments(record.location);
    fs = source;
    if (source is GitHubWorkspaceFs) {
      // Media and branch requests can outlive navigation. During navigation
      // the warning is shown after the task's own completion status.
      source.onAnonymousFallback = () {
        if (!busy && identical(fs, source) && _pendingOpen == null) {
          _promptForToken(_expiredToken);
        }
      };
    }
    tree = nodes;
    _titles = titles;
    if (!refreshing) query = '';
    if (!refreshing || relPath != path) {
      history.reset(
        HistoryEntry(
          path,
          state: state,
          isSource: isSource && preferredPath == path,
        ),
      );
    }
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
    _completed = {};
    _atBottom = false;
    _suppressBottomUntilLeave = false;
    fs = null;
    content = title = activeHeading = '';
    headings = const [];
    tree = const [];
    _titles = {};
    revision++;
  }

  Future<String> _readText(
    WorkspaceFs source,
    String path, {
    bool cachedOnly = false,
  }) async {
    final text = cachedOnly && source is GitHubWorkspaceFs
        ? await source.readTextFile(path, cachedOnly: true)
        : await source.readTextFile(path);
    if (text.contains('\x00')) throw const FormatException('非文本文件');
    return text;
  }

  Future<_LoadedDocument> _load(
    WorkspaceFs source,
    String path, {
    bool cachedOnly = false,
  }) async {
    final modified = await source.getLastModified(path);
    final text = await _readText(source, path, cachedOnly: cachedOnly);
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
    _atBottom = false;
    _suppressBottomUntilLeave = false;
    final saved = history.current?.state;
    activeHeading = anchor ?? saved?.anchorHeadingId ?? '';
    scrollProgress.value = anchor == null ? saved?.scrollRatio ?? 0 : 0;
    find = const FindState();
    barHidden = false;
    revision++;
    _remember();
  }

  void filter(String value) {
    query = value;
    _notify();
  }

  bool get canCopyLocalPath => !atHome && (fs?.supportsLocalPath ?? false);
  bool get canRevealInFileManager =>
      canCopyLocalPath &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  Future<bool> revealNodeInFileManager(DocumentNode node) async {
    if (!canRevealInFileManager) return false;
    final source = fs!;
    bool failed() {
      if (!_disposed && fs == source) {
        status(
          defaultTargetPlatform == TargetPlatform.windows
              ? '无法在文件资源管理器中显示，文件可能已被移动或删除'
              : '无法在访达中显示，文件可能已被移动或删除',
        );
      }
      return false;
    }

    try {
      final localPath = await source.resolveLocalPath(node.relPath);
      if (_disposed || fs != source || localPath == null) return false;
      final ok = await _revealFile(localPath);
      if (_disposed || fs != source) return ok;
      if (!ok) return failed();
      return ok;
    } on FileSystemException {
      return failed();
    } on PlatformException {
      return failed();
    } on MissingPluginException {
      return failed();
    }
  }

  Future<bool> copyNodeLocalPath(DocumentNode node) async {
    if (!canCopyLocalPath) return false;
    final source = fs!;
    try {
      final localPath = await source.resolveLocalPath(node.relPath);
      if (_disposed || fs != source || localPath == null) return false;
      await Clipboard.setData(ClipboardData(text: localPath));
      if (!_disposed && fs == source) status('已复制路径');
      return true;
    } on FileSystemException {
      if (!_disposed && fs == source) status('无法获取本地路径，文件可能已被移动或删除');
      return false;
    } on PlatformException {
      if (!_disposed && fs == source) status('复制失败，请重试');
      return false;
    }
  }

  Future<bool> copyNodeRelativePath(DocumentNode node) async {
    if (atHome) return false;
    final source = fs;
    if (source == null) return false;
    try {
      await Clipboard.setData(ClipboardData(text: node.relPath));
      if (!_disposed && fs == source) status('已复制相对路径');
      return true;
    } on PlatformException {
      if (!_disposed && fs == source) status('复制失败，请重试');
      return false;
    }
  }

  String? gitHubWebUrlFor(DocumentNode node) {
    if (atHome || gitHub == null) return null;
    return gitHub!.webUrlFor(node.relPath, isDirectory: node.isDirectory);
  }

  Future<bool> openNodeOnGitHub(DocumentNode node) async {
    final source = fs;
    final url = gitHubWebUrlFor(node);
    if (source == null || url == null) return false;
    try {
      final ok = await _launchExternalUrl(Uri.parse(url));
      if (!ok && !_disposed && fs == source) status('无法打开：$url');
      return ok;
    } catch (_) {
      if (!_disposed && fs == source) status('无法打开：$url');
      return false;
    }
  }

  Future<bool> copyNodeGitHubUrl(DocumentNode node) async {
    final source = fs;
    final url = gitHubWebUrlFor(node);
    if (source == null || url == null) return false;
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (!_disposed && fs == source) status('已复制 GitHub 链接');
      return true;
    } on PlatformException {
      if (!_disposed && fs == source) status('复制失败，请重试');
      return false;
    }
  }

  void toggleCompleted(String path) => setCompleted(path, !isCompleted(path));

  void setCompleted(String path, bool completed) {
    if (atHome) return;
    final location = workspace!.location;
    if (completed) {
      _completed.add(path);
      if (path == relPath) _suppressBottomUntilLeave = false;
    } else {
      _completed.remove(path);
      if (path == relPath && !isSource) {
        _suppressBottomUntilLeave = _atBottom || scrollProgress.value >= 0.98;
      }
    }
    unawaited(store.saveCompletedDocuments(location, _completed));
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
    final current = fs;
    final _LoadedDocument loaded;
    try {
      loaded = await _load(fs!, path);
    } on GitHubRequestCancelled {
      rethrow;
    } on GitHubException {
      rethrow;
    } catch (_) {
      status('无法读取「$path」，请检查文件权限和 UTF-8 编码。');
      return;
    }
    await capture();
    if (current != fs) return;
    final saved = store.readingState(workspace!.location, path);
    history.push(HistoryEntry(path, isSource: source, state: saved));
    _display(loaded, anchor: anchor);
  }

  Future<void> back() => _move(false);
  Future<void> forward() => _move(true);
  Future<void> _move(bool forward) => _navigate(() async {
    final current = fs;
    while (true) {
      final visit = forward ? history.next : history.previous;
      if (visit == null) {
        if (isSource && !forward) await _goHome();
        return;
      }
      final _LoadedDocument loaded;
      try {
        loaded = await _load(fs!, visit.relPath);
      } on GitHubRequestCancelled {
        rethrow;
      } catch (_) {
        if (!isSource) rethrow;
        history.discardAdjacent(forward: forward);
        if (forward && !history.canGoForward) forward = false;
        continue;
      }
      await capture();
      if (current != fs) return;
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

  LinkResolver _links(WorkspaceFs source) => LinkResolver(
    source.exists,
    kind: source.record.kind,
    notFoundMessage: source is GitHubWorkspaceFs
        ? _missingGitHubPath(source.truncated)
        : null,
  );

  Future<void> openLink(String href) async {
    if (atHome || busy) return;
    final before = revision;
    try {
      final target = await _links(fs!).resolve(relPath, href);
      if (revision != before) return;
      if (target.kind == LinkKind.anchor) {
        await jump(target.anchor!);
      } else if (target.kind == LinkKind.external) {
        if (!await _launchExternalUrl(target.url!)) {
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
      final text = await _readText(
        source,
        path,
        cachedOnly: source is GitHubWorkspaceFs,
      );
      if (before != revision || busy) return;
      _modified = modified;
      if (text == content) return;
      await capture();
      if (before != revision || busy) return;
      _display((path: path, text: text, modified: modified));
      status('文件已更新，已刷新正文');
    } catch (_) {
      // A missing or evicted GitHub blob can only be fetched on explicit refresh.
      if (source is GitHubWorkspaceFs) return;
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

  void setFontSize(int size) =>
      setPreferences(preferences.copyWith(fontSize: size));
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
    final eventRevision = event['revision'];
    if (eventRevision != null && eventRevision != revision) return;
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
        var newlyCompleted = false;
        if (!isSource) {
          final atBottom = event['atBottom'] as bool?;
          final userScrolled = event['userScrolled'] as bool?;
          final movedDown =
              event['movedDown'] as bool? ?? (event['direction'] != 'up');
          if (atBottom != null) {
            _atBottom = atBottom;
            if (!atBottom) _suppressBottomUntilLeave = false;
          }
          if (atBottom == true &&
              userScrolled == true &&
              movedDown &&
              !_suppressBottomUntilLeave &&
              relPath.isNotEmpty &&
              _completed.add(relPath)) {
            newlyCompleted = true;
            unawaited(
              store.saveCompletedDocuments(workspace!.location, _completed),
            );
          }
        }
        if (wasHidden == barHidden && !newlyCompleted) return;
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
      case 'refresh':
        unawaited(refreshWorkspace());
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
    _api.close();
    tokenRequest.dispose();
    scrollProgress.dispose();
    _timer?.cancel();
    super.dispose();
  }
}
