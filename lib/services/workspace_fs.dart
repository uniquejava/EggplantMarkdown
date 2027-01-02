import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../domain/document_tree_builder.dart';
import '../domain/models.dart';
import 'github_api.dart';
import 'github_cache.dart';
import 'github_workspace_fs.dart';

export 'github_workspace_fs.dart';

const _storage = MethodChannel('com.eggplant.markdown/storage');

abstract class WorkspaceFs {
  WorkspaceFs(this.record);
  final WorkspaceRecord record;

  factory WorkspaceFs.forRecord(
    WorkspaceRecord record, {
    GitHubApi? gitHubApi,
    GitHubCache? gitHubCache,
  }) {
    if (record.location.startsWith('github://')) {
      return GitHubWorkspaceFs(record, api: gitHubApi, cache: gitHubCache);
    }
    return record.location.startsWith('content://')
        ? AndroidSafWorkspaceFs(record)
        : IoWorkspaceFs(record);
  }

  static Future<WorkspaceRecord?> pick(WorkspaceKind kind) async {
    final folder = kind == WorkspaceKind.folder;
    if (Platform.isAndroid) {
      final response = await _storage.invokeMapMethod<String, String>(
        folder ? 'pickFolder' : 'pickFile',
      );
      if (response == null) return null;
      return WorkspaceRecord(
        kind: kind,
        location: response['uri']!,
        name: response['name']!,
      );
    }
    final path = folder
        ? (await FilePicker.pickDirectory(dialogTitle: '打开文件夹'))?.toFilePath()
        : (await FilePicker.pickFile(
            dialogTitle: '打开单个文件',
            type: FileType.custom,
            allowedExtensions: ['md', 'markdown'],
          ))?.path;
    if (path == null) return null;
    if (Platform.isMacOS) await _storage.invokeMethod<void>('bookmark', path);
    return WorkspaceRecord(kind: kind, location: path, name: p.basename(path));
  }

  static Future<bool> revealInFileManager(String path) async {
    final result = await _storage.invokeMethod<bool>(
      'revealInFileManager',
      path,
    );
    return result ?? false;
  }

  bool get supportsLocalPath => false;
  Future<String?> resolveLocalPath(String relPath) async => null;

  Future<List<String>> listMarkdownEntries();
  Future<String> readTextFile(String relPath);
  Future<Uint8List> readBytes(String relPath);

  /// Only regular files are considered readable targets.
  Future<bool> exists(String relPath);
  Future<int> getLastModified(String relPath);
  Future<void> close() async {}

  void checkPath(String path) {
    if (!isSafeRelativePath(path) ||
        (!record.isFolder && path != record.name)) {
      throw FileSystemException('路径超出工作区', path);
    }
  }
}

class IoWorkspaceFs extends WorkspaceFs {
  IoWorkspaceFs(super.record);
  static Future<WorkspaceRecord> fromPath(String path) async {
    final normalized = p.normalize(p.absolute(path));
    final folder = await Directory(normalized).exists();
    return WorkspaceRecord(
      kind: folder ? WorkspaceKind.folder : WorkspaceKind.file,
      location: normalized,
      name: p.basename(normalized),
    );
  }

  late final Future<String> _root = _resolveRoot();
  String? _scopedPath;

  Future<String> _resolveRoot() async {
    var path = record.location;
    if (Platform.isMacOS) {
      try {
        _scopedPath = await _storage.invokeMethod<String>(
          'resolveBookmark',
          path,
        );
        path = _scopedPath ?? path;
      } on MissingPluginException {
        // Direct paths also work without the macOS host in Flutter tests.
      }
    }
    return File(path).resolveSymbolicLinks();
  }

  @override
  Future<void> close() async {
    final path = _scopedPath;
    if (path == null) return;
    _scopedPath = null;
    await _storage.invokeMethod<void>('releaseBookmark', path);
  }

  @override
  bool get supportsLocalPath => true;

  @override
  Future<String?> resolveLocalPath(String relPath) async {
    checkPath(relPath);
    final root = await _root;
    if (!record.isFolder) {
      if (!await File(root).exists()) {
        throw FileSystemException('文件不存在', relPath);
      }
      return root;
    }

    final target = p.joinAll([root, ...relPath.split('/')]);
    final type = await FileSystemEntity.type(target, followLinks: true);
    if (type == FileSystemEntityType.notFound) {
      throw FileSystemException('文件或文件夹不存在', relPath);
    }
    final resolved = type == FileSystemEntityType.directory
        ? await Directory(target).resolveSymbolicLinks()
        : await File(target).resolveSymbolicLinks();
    if (!p.isWithin(root, resolved)) {
      throw FileSystemException('路径超出工作区', relPath);
    }
    return resolved;
  }

  Future<File> _file(String path) async {
    checkPath(path);
    final root = await _root;
    if (!record.isFolder) return File(root);
    final resolved = await File(p.join(root, path)).resolveSymbolicLinks();
    if (!p.isWithin(root, resolved)) throw FileSystemException('路径超出工作区', path);
    return File(resolved);
  }

  @override
  Future<List<String>> listMarkdownEntries() async {
    if (!record.isFolder) return [record.name];
    final root = await _root;
    final files = <String>[];
    Future<void> visit(Directory directory) async {
      await for (final entity in directory.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (skipSegment(name)) continue;
        if (entity is Directory) {
          await visit(entity);
        } else if (entity is File && isMarkdown(name)) {
          // Document IDs and Markdown links always use URL separators.
          files.add(p.split(p.relative(entity.path, from: root)).join('/'));
        }
      }
    }

    await visit(Directory(root));
    return files;
  }

  @override
  Future<String> readTextFile(String relPath) async =>
      (await _file(relPath)).readAsString();
  @override
  Future<Uint8List> readBytes(String relPath) async =>
      (await _file(relPath)).readAsBytes();
  @override
  Future<bool> exists(String relPath) async {
    try {
      return await (await _file(relPath)).exists();
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<int> getLastModified(String relPath) async =>
      (await (await _file(relPath)).lastModified()).millisecondsSinceEpoch;
}

class AndroidSafWorkspaceFs extends WorkspaceFs {
  AndroidSafWorkspaceFs(super.record);

  Json _args([String? path]) {
    if (path != null) checkPath(path);
    return {
      'uri': record.location,
      'folder': record.isFolder,
      'name': record.name,
      'relPath': path,
    };
  }

  @override
  Future<List<String>> listMarkdownEntries() async => (await _storage
      .invokeListMethod<String>('listMarkdownEntries', _args()))!;
  @override
  Future<String> readTextFile(String relPath) async =>
      (await _storage.invokeMethod<String>('readTextFile', _args(relPath)))!;
  @override
  Future<Uint8List> readBytes(String relPath) async =>
      (await _storage.invokeMethod<Uint8List>('readBytes', _args(relPath)))!;
  @override
  Future<bool> exists(String relPath) async =>
      (await _storage.invokeMethod<bool>('exists', _args(relPath)))!;
  @override
  Future<int> getLastModified(String relPath) async =>
      (await _storage.invokeMethod<int>('getLastModified', _args(relPath)))!;
}
