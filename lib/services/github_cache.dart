import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:path_provider/path_provider.dart';

import '../domain/models.dart';

/// Best-effort cache. The OS may evict any entry between calls.
class GitHubCache extends ChangeNotifier {
  GitHubCache({this._directory}) : _enabled = true;
  GitHubCache.disabled() : _directory = null, _enabled = false;

  final Directory? _directory;
  final bool _enabled;
  late final Future<Directory?> _root = _resolve();
  int _generation = 0;
  int get generation => _generation;
  Future<void> _pending = Future.value();

  Future<Directory?> _resolve() async {
    if (!_enabled) return null;
    try {
      final parent = _directory ?? await getTemporaryDirectory();
      return Directory('${parent.path}/github-cache');
    } on Exception {
      return null;
    }
  }

  Future<Uint8List?> read(String key) async {
    final version = generation;
    await _pending;
    final root = await _root;
    if (root == null || version != generation || !_safeKey.hasMatch(key)) {
      return null;
    }
    try {
      final bytes = await File('${root.path}/$key').readAsBytes();
      return version == generation ? bytes : null;
    } on FileSystemException {
      return null;
    }
  }

  static final _safeKey = RegExp(r'^[a-zA-Z0-9_-]+$');

  // Serialize publication with deletion so even a rename already in progress
  // finishes before clear() removes the directory.
  Future<void> write(String key, Uint8List bytes, {required int generation}) {
    if (generation != _generation) return Future.value();
    return _pending = _pending.then((_) => _write(key, bytes, generation));
  }

  Future<void> _write(String key, Uint8List bytes, int version) async {
    final root = await _root;
    if (root == null || version != generation || !_safeKey.hasMatch(key)) {
      return;
    }
    try {
      await root.create(recursive: true);
      // Publish completed entries atomically, including large tree snapshots.
      final path = '${root.path}/$key';
      final temp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
      await temp.writeAsBytes(bytes);
      await temp.rename(path);
    } on FileSystemException {
      // A cache write must never prevent reading a document.
    }
  }

  /// Drops every cached blob and tree snapshot, e.g. after the token that
  /// fetched private content is removed.
  Future<void> clear() {
    _generation++;
    final deletion = _pending = _pending.then((_) => _delete());
    notifyListeners();
    return deletion;
  }

  Future<void> _delete() async {
    final root = await _root;
    if (root == null) return;
    try {
      if (await root.exists()) await root.delete(recursive: true);
    } on FileSystemException {
      // Best effort, like every other cache operation.
    }
  }

  String _key(String id) => 'meta-${sha256.convert(utf8.encode(id))}';

  Future<Json?> metadata(String id) async {
    final bytes = await read(_key(id));
    if (bytes == null) return null;
    try {
      final data = jsonDecode(utf8.decode(bytes));
      return data is Json ? data : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> saveMetadata(String id, Json data, {required int generation}) =>
      write(_key(id), utf8.encode(jsonEncode(data)), generation: generation);
}
