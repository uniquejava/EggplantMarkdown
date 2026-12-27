import 'package:path/path.dart' as p;

import 'models.dart';
import 'natural_sort.dart';

bool isMarkdown(String path) =>
    const {'.md', '.markdown'}.contains(p.posix.extension(path).toLowerCase());
bool skipSegment(String name) =>
    name.startsWith('.') || name == 'node_modules' || name == 'build';
bool isSafeRelativePath(String path) =>
    !path.contains('\x00') &&
    !path.contains('\\') &&
    path
        .split('/')
        .every((part) => part.isNotEmpty && part != '.' && part != '..');

final _chapter = RegExp(r'^(\d+)(?:[ ·.、_-]|$)');

/// A path is indexed once. Only ancestors of visible Markdown leaves exist.
class DocumentTreeBuilder {
  List<DocumentNode> build(Map<String, String?> titles) {
    final root = _Branch('');
    for (final entry in titles.entries) {
      final path = entry.key;
      if (!isMarkdown(path) || !isSafeRelativePath(path)) continue;
      final parts = path.split('/');
      if (parts.any(skipSegment)) continue;
      var dir = root;
      for (final name in parts.take(parts.length - 1)) {
        dir = dir.folders.putIfAbsent(
          name,
          () => _Branch(p.posix.join(dir.path, name)),
        );
      }
      dir.files[path] = entry.value;
    }
    return root.nodes();
  }
}

class _Branch {
  _Branch(this.path);
  final String path;
  final folders = <String, _Branch>{};
  final files = <String, String?>{};

  List<DocumentNode> nodes() {
    final children = <String, DocumentNode>{};
    for (final entry in folders.entries) {
      final folder = entry.value;
      if (folder.folders.isEmpty &&
          folder.files.length == 1 &&
          p.posix.basename(folder.files.keys.single).toLowerCase() ==
              'readme.md') {
        final title = folder.files.values.single ?? entry.key;
        children[entry.key] = DocumentNode(
          relPath: folder.files.keys.single,
          displayTitle: title,
          chapterNumber:
              _chapter.firstMatch(title)?[1] ??
              _chapter.firstMatch(entry.key)?[1],
        );
      } else {
        children[entry.key] = DocumentNode(
          relPath: folder.path,
          displayTitle: entry.key,
          children: folder.nodes(),
        );
      }
    }
    for (final entry in files.entries) {
      final name = p.posix.basename(entry.key);
      children[name] = DocumentNode(
        relPath: entry.key,
        displayTitle: entry.value ?? name,
      );
    }
    final names = children.keys.toList()
      ..sort((a, b) {
        if (path.isEmpty) {
          final pinA = a.toLowerCase() == 'readme.md',
              pinB = b.toLowerCase() == 'readme.md';
          if (pinA != pinB) return pinA ? -1 : 1;
        }
        final order = naturalCompare(a, b);
        return order == 0 ? a.compareTo(b) : order;
      });
    return [for (final name in names) children[name]!];
  }
}

Iterable<DocumentNode> documents(Iterable<DocumentNode> nodes) sync* {
  for (final node in nodes) {
    if (node.isDirectory) {
      yield* documents(node.children);
    } else {
      yield node;
    }
  }
}

List<DocumentNode> filterTree(List<DocumentNode> nodes, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return nodes;
  final matches = <DocumentNode>[];
  for (final node in nodes) {
    if (node.displayTitle.toLowerCase().contains(q) ||
        node.relPath.toLowerCase().contains(q)) {
      matches.add(node);
    } else if (node.isDirectory) {
      final children = filterTree(node.children, q);
      if (children.isNotEmpty) {
        matches.add(
          DocumentNode(
            relPath: node.relPath,
            displayTitle: node.displayTitle,
            children: children,
          ),
        );
      }
    }
  }
  return matches;
}
