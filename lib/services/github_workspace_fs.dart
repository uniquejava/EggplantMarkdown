import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/document_tree_builder.dart';
import '../domain/models.dart';
import 'github_api.dart';
import 'github_cache.dart';
import 'workspace_fs.dart';

typedef _Blob = ({String sha, int size});
typedef _Tree = ({String commit, Map<String, _Blob> blobs, bool truncated});
typedef _Generation = ({int cache, int token});

_Generation _generation(GitHubApi api, GitHubCache cache) =>
    (cache: cache.generation, token: api.tokenGeneration);

class GitHubWorkspaceFs extends WorkspaceFs {
  GitHubWorkspaceFs(
    WorkspaceRecord record, {
    GitHubApi? api,
    GitHubCache? cache,
  }) : this._(
         record,
         api == null ? GitHubApi() : GitHubApi.forWorkspace(api),
         api == null,
         cache ?? GitHubCache(),
       );

  GitHubWorkspaceFs._(super.record, this._api, this._ownsApi, this._cache)
    : location = GitHubLocation.fromRecord(record) {
    _cache.addListener(_clearMemory);
  }

  final GitHubLocation location;
  final GitHubApi _api;
  final bool _ownsApi;
  final GitHubCache _cache;
  final _memory = <String, Uint8List>{};
  final _inFlight = <(_Generation, String), Future<Uint8List>>{};
  _Tree? _tree;
  _Generation? _pendingSnapshot;
  String? _urlKey;
  Future<void>? _loading;
  bool _offline = false;
  bool _closed = false;

  _Generation get _current => _generation(_api, _cache);

  void _check(_Generation start) {
    if (_closed || start != _current) throw const GitHubRequestCancelled();
  }

  void _clearMemory() {
    _memory.clear();
    _inFlight.clear();
  }

  String? get commit => _tree?.commit;
  bool get truncated => _tree?.truncated ?? false;
  bool get offline => _offline;
  bool get anonymousFallback => _api.anonymousFallback;
  set onAnonymousFallback(void Function()? notify) =>
      _api.onAnonymousFallback = notify;
  Future<List<String>> branches() => _api.branches(location);

  /// Remember how a pasted URL split into ref/path, even for a default branch.
  static Future<GitHubWorkspaceFs> fromUrl(
    GitHubUrl url,
    GitHubApi parent,
    GitHubCache cache,
  ) async {
    final api = GitHubApi.forWorkspace(parent);
    final start = _generation(api, cache);
    final key = 'url:${url.cacheKey}';
    final ({GitHubLocation location, String commit}) resolved;
    try {
      resolved = await api.resolve(url);
    } on GitHubNetworkError {
      final alias = await cache.metadata(key);
      if (start != _generation(api, cache)) {
        throw const GitHubRequestCancelled();
      }
      if (alias?['location'] case String value) {
        final location = GitHubLocation.tryParse(value, isFile: url.isFile);
        if (location != null) {
          final fs = GitHubWorkspaceFs._(
            location.toRecord(),
            api,
            false,
            cache,
          );
          try {
            if (await fs._restore(start)) return fs;
          } finally {
            if (!fs.offline) await fs.close();
          }
        }
      }
      rethrow;
    }
    if (start != _generation(api, cache)) throw const GitHubRequestCancelled();
    final fs = GitHubWorkspaceFs._(
      resolved.location.toRecord(),
      api,
      false,
      cache,
    );
    try {
      await fs._load(start, resolved.commit);
      fs._check(start);
      fs._urlKey = key;
      return fs;
    } catch (_) {
      await fs.close();
      rethrow;
    }
  }

  Future<void> initialize() async {
    if (_closed) throw const GitHubRequestCancelled();
    if (_tree != null) return;
    try {
      await (_loading ??= _load(_current));
    } finally {
      _loading = null;
    }
  }

  Future<void> _load(_Generation start, [String? resolved]) async {
    try {
      final sha = resolved ?? await _api.commit(location);
      _check(start);
      final tree = await _fetch(sha);
      _check(start);
      _tree = tree;
      _pendingSnapshot = start;
    } on GitHubNetworkError {
      _check(start);
      if (!await _restore(start)) rethrow;
    }
  }

  Future<_Tree> _fetch(String commit) async {
    final json = await _api.tree(location, commit);
    final blobs = <String, _Blob>{};
    final root = location.path;
    final prefix = root.isEmpty ? '' : '$root/';
    for (final entry in json['tree'] as List) {
      if (entry case {'type': 'blob', 'path': String path, 'sha': String sha}) {
        if (!isSafeRelativePath(path)) continue;
        if (location.isFile ? path != root : !path.startsWith(prefix)) continue;
        final relative = location.isFile
            ? record.name
            : path.substring(prefix.length);
        blobs[relative] = (sha: sha, size: entry['size'] as int? ?? 0);
      }
    }
    final truncated = json['truncated'] == true;
    if (root.isNotEmpty && blobs.isEmpty) {
      throw GitHubPathNotFound(truncated: truncated);
    }
    return (commit: commit, blobs: blobs, truncated: truncated);
  }

  Future<void> _save(_Generation start) async {
    _check(start);
    final tree = _tree!;
    await _cache.saveMetadata(record.location, {
      'commit': tree.commit,
      'truncated': tree.truncated,
      'blobs': {
        for (final e in tree.blobs.entries) e.key: [e.value.sha, e.value.size],
      },
    }, generation: start.cache);
    _check(start);
    final key = _urlKey;
    if (key != null) {
      await _cache.saveMetadata(key, {
        'location': record.location,
      }, generation: start.cache);
      _check(start);
      _urlKey = null;
    }
  }

  Future<bool> _restore(_Generation start) async {
    final snapshot = await _cache.metadata(record.location);
    _check(start);
    if (snapshot case {
      'commit': String sha,
      'truncated': bool truncated,
      'blobs': Json items,
    }) {
      final blobs = <String, _Blob>{};
      for (final e in items.entries) {
        if (e.value case [String id, int size]) {
          blobs[e.key] = (sha: id, size: size);
        } else {
          return false;
        }
      }
      _tree = (commit: sha, blobs: blobs, truncated: truncated);
      _offline = true;
      return true;
    }
    return false;
  }

  /// Retain the last usable snapshot if the new document fails to load.
  Future<bool> refresh({Future<void> Function()? reload}) async {
    final start = _current;
    final commit = await _api.commit(location);
    _check(start);
    if (commit == _tree?.commit) {
      _offline = false;
      return false;
    }
    final previous = _tree;
    final pending = _pendingSnapshot;
    final offline = _offline;
    final tree = await _fetch(commit);
    _check(start);
    _tree = tree;
    _pendingSnapshot = null;
    _offline = false;
    try {
      await reload?.call();
      _check(start);
    } catch (_) {
      _tree = previous;
      _pendingSnapshot = pending;
      _offline = offline;
      rethrow;
    }
    await _save(start);
    _check(start);
    return true;
  }

  @override
  Future<List<String>> listMarkdownEntries() async {
    await initialize();
    return [
      for (final path in _tree!.blobs.keys)
        if (isMarkdown(path) &&
            (location.isFile || !path.split('/').any(skipSegment)))
          path,
    ];
  }

  @override
  Future<bool> exists(String relPath) async {
    try {
      checkPath(relPath);
    } on FileSystemException {
      return false;
    }
    await initialize();
    return _tree!.blobs.containsKey(relPath);
  }

  _Blob _blob(String path) {
    checkPath(path);
    return _tree?.blobs[path] ??
        (throw GitHubPathNotFound(truncated: truncated));
  }

  @override
  Future<int> getLastModified(String relPath) async {
    // Use 56 bits so the value is positive on both platforms, even for a
    // leading zero in the blob ID. This method never initializes the tree.
    final digest = sha256.convert(utf8.encode(_blob(relPath).sha));
    return digest.bytes.take(7).fold<int>(0, (v, b) => (v << 8) | b) + 1;
  }

  Future<Uint8List> _read(String relPath, {bool cachedOnly = false}) async {
    final start = _current;
    checkPath(relPath);
    await initialize();
    _check(start);
    final sha = _blob(relPath).sha;
    final bytes = _memory[sha];
    if (bytes != null) return bytes;
    final commit = _tree!.commit;
    Future<Uint8List> fetch() async {
      final cached = await _cache.read(sha);
      _check(start);
      if (cached != null) return cached;
      if (cachedOnly) throw const GitHubNetworkError();
      final root = location.path;
      final path = location.isFile
          ? root
          : root.isEmpty
          ? relPath
          : '$root/$relPath';
      final Uint8List bytes;
      try {
        bytes = await _api.blob(location, commit, path, sha);
      } on GitHubPathNotFound {
        throw GitHubPathNotFound(truncated: truncated);
      }
      _check(start);
      await _cache.write(sha, bytes, generation: start.cache);
      return bytes;
    }

    final key = (start, sha);
    final result = _inFlight.putIfAbsent(key, fetch);
    try {
      final bytes = await result;
      _check(start);
      return _memory[sha] = bytes;
    } catch (_) {
      _check(start);
      rethrow;
    } finally {
      _inFlight.remove(key);
    }
  }

  @override
  Future<Uint8List> readBytes(String relPath) => _read(relPath);

  @override
  Future<String> readTextFile(String relPath, {bool cachedOnly = false}) async {
    final text = utf8.decode(await _read(relPath, cachedOnly: cachedOnly));
    if (text.contains('\x00')) throw const FormatException();
    // Normal opens read the selected document before indexing titles. Keep
    // both the old tree and the URL pointing to it until that read succeeds.
    final pending = _pendingSnapshot;
    if (pending != null && !cachedOnly) {
      _pendingSnapshot = null;
      await _save(pending);
    }
    return text;
  }

  @override
  Future<void> close() async {
    _closed = true;
    _api.onAnonymousFallback = null;
    _cache.removeListener(_clearMemory);
    if (_ownsApi) _api.close();
    _clearMemory();
  }
}
