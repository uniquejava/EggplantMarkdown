import 'package:path/path.dart' as p;

import 'document_tree_builder.dart';
import 'models.dart';

enum LinkKind {
  anchor,
  external,
  markdown,
  source,
  requiresFolderScope,
  invalidLink,
}

class ResolvedLink {
  const ResolvedLink(
    this.kind, {
    this.relPath,
    this.anchor,
    this.url,
    this.reason,
  });
  final LinkKind kind;
  final String? relPath, anchor, reason;
  final Uri? url;

  String get badge => sourceBadge(relPath!);
  String get language => sourceLanguage(relPath!);
}

const _languages = {
  'blood': 'rust',
  'rs': 'rust',
  'dart': 'dart',
  'ts': 'typescript',
  'tsx': 'typescript',
  'js': 'javascript',
  'jsx': 'javascript',
  'mjs': 'javascript',
  'cjs': 'javascript',
  'py': 'python',
  'sh': 'bash',
  'bash': 'bash',
  'zsh': 'bash',
  'json': 'json',
  'jsonc': 'json',
  'yaml': 'yaml',
  'yml': 'yaml',
  'toml': 'ini',
  'ini': 'ini',
  'sql': 'sql',
  'go': 'go',
  'java': 'java',
  'kt': 'kotlin',
  'kts': 'kotlin',
  'swift': 'swift',
  'c': 'c',
  'h': 'c',
  'cpp': 'cpp',
  'hpp': 'cpp',
  'cc': 'cpp',
  'cs': 'csharp',
  'xml': 'xml',
  'html': 'xml',
  'htm': 'xml',
  'css': 'css',
  'scss': 'scss',
  'txt': 'plaintext',
  'gitignore': 'plaintext',
  'env': 'ini',
  'makefile': 'makefile',
  'dockerfile': 'dockerfile',
  'gradle': 'gradle',
  'rb': 'ruby',
  'php': 'php',
  'lua': 'lua',
  'vue': 'xml',
  'diff': 'diff',
  'log': 'plaintext',
  'properties': 'properties',
  'lock': 'plaintext',
  'conf': 'ini',
  'csv': 'plaintext',
  'license': 'plaintext',
  'mod': 'plaintext',
  'r': 'r',
  'scala': 'scala',
  'bat': 'dos',
};

String sourceBadge(String path) =>
    p.posix.basename(path).split('.').last.toLowerCase();
String sourceLanguage(String path) =>
    _languages[sourceBadge(path)] ?? 'plaintext';

class LinkResolver {
  const LinkResolver(
    this.exists, {
    this.kind = WorkspaceKind.folder,
    this.notFoundMessage,
  });
  final Future<bool> Function(String) exists;
  final WorkspaceKind kind;
  final String? notFoundMessage;

  ResolvedLink _invalid(String reason) =>
      ResolvedLink(LinkKind.invalidLink, reason: reason);

  String _decode(String value) => Uri.decodeComponent(
    value.replaceAllMapped(
      RegExp(r'[^\x00-\x7f]+'),
      (m) => Uri.encodeComponent(m[0]!),
    ),
  );

  Future<ResolvedLink> resolve(String current, String href) async {
    final raw = href.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null || raw.isEmpty) return _invalid('链接为空或格式错误');
    if (const {'http', 'https', 'mailto'}.contains(uri.scheme)) {
      if (uri.scheme == 'mailto' ? uri.path.isEmpty : uri.host.isEmpty) {
        return _invalid('网址格式错误：$raw');
      }
      return ResolvedLink(LinkKind.external, url: uri);
    }
    if (uri.hasScheme || uri.hasAuthority) return _invalid('不支持此链接：$raw');
    // Decode before normalization so encoded dot segments cannot leave the root.
    String path;
    String? anchor;
    try {
      final pieces = raw.split('#');
      path = _decode(pieces.first.split('?').first);
      if (pieces.length > 1) {
        anchor = _decode(pieces.skip(1).join('#'));
      }
    } on FormatException {
      return _invalid('链接编码错误：$raw');
    } on ArgumentError {
      return _invalid('链接编码错误：$raw');
    }
    if (path.isEmpty && anchor != null) {
      return ResolvedLink(LinkKind.anchor, anchor: anchor);
    }
    if (path.isEmpty ||
        path.startsWith('/') ||
        path.contains('\\') ||
        path.contains('\x00')) {
      return _invalid('只支持当前目录内的相对路径：$path');
    }
    final target = p.posix.normalize(
      p.posix.join(p.posix.dirname(current), path),
    );
    if (kind == WorkspaceKind.file && target != current) {
      return ResolvedLink(
        LinkKind.requiresFolderScope,
        reason: '当前只打开了单个文件。请选择包含本篇文章和「$path」的教程根目录，继续跳转。',
      );
    }
    if (target != '.' && !isSafeRelativePath(target)) {
      return _invalid('链接超出已打开的文件夹：$path');
    }
    if (target == current && anchor != null) {
      return ResolvedLink(LinkKind.anchor, anchor: anchor);
    }

    final directory =
        target == '.' ||
        path.endsWith('/') ||
        path.endsWith('/..') ||
        path.endsWith('/.');
    if (!directory && await exists(target)) {
      if (isMarkdown(target)) {
        return ResolvedLink(LinkKind.markdown, relPath: target, anchor: anchor);
      }
      if (_languages.containsKey(sourceBadge(target))) {
        return ResolvedLink(LinkKind.source, relPath: target);
      }
      return _invalid('不支持阅读此文件类型：$path');
    }
    final readme = target == '.' ? 'README.md' : '$target/README.md';
    if (await exists(readme)) {
      return ResolvedLink(LinkKind.markdown, relPath: readme, anchor: anchor);
    }
    return _invalid(
      notFoundMessage ??
          (directory ? '目录不存在或缺少 README.md：$path' : '找不到文件或目录首页：$path'),
    );
  }
}
