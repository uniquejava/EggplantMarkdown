import 'dart:convert';
import 'dart:typed_data';

import 'package:eggplant_markdown/domain/document_tree_builder.dart';
import 'package:eggplant_markdown/domain/models.dart';
import 'package:eggplant_markdown/services/workspace_fs.dart';

const chapter = '09-injection/README.md';
const article = '# 09 · 给同一本书换运费\n## 完整示例\n## 动手练习';
const tutorial = WorkspaceRecord(
  kind: WorkspaceKind.folder,
  location: '/books/learn-blood',
  name: 'learn-blood',
);
const single = WorkspaceRecord(
  kind: WorkspaceKind.file,
  location: '/books/learn-blood/$chapter',
  name: 'README.md',
);

class MemoryWorkspace extends WorkspaceFs {
  MemoryWorkspace([super.record = tutorial]);
  int modified = 1;
  final files = {
    'README.md': '# 目录\n## 章节目录',
    chapter: article,
    '08-download/README.md': '# 08 · 下载',
    '09-injection/starter/main.blood': 'fn main() {}\n',
  };
  @override
  Future<bool> exists(String relPath) async => files.containsKey(relPath);
  @override
  Future<int> getLastModified(String relPath) async => modified;
  @override
  Future<List<String>> listMarkdownEntries() async =>
      files.keys.where(isMarkdown).toList();
  @override
  Future<Uint8List> readBytes(String relPath) async =>
      utf8.encode(files[relPath]!);
  @override
  Future<String> readTextFile(String relPath) async => files[relPath]!;
}
