import '../domain/document_tree_builder.dart';
import '../domain/models.dart';
import 'github_errors.dart';

final _owner = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9-]*$');
final _repo = RegExp(r'^[a-zA-Z0-9_.-]+$');
bool _validRepo(String owner, String repo) =>
    _owner.hasMatch(owner) && _repo.hasMatch(repo) && isSafeRelativePath(repo);

String _decode(String part) {
  try {
    // Preserve literal Unicode alongside percent-encoded GitHub paths.
    return Uri.decodeComponent(
      part.replaceAllMapped(
        RegExp(r'[^\x00-\x7f]+'),
        (m) => Uri.encodeComponent(m[0]!),
      ),
    );
  } on ArgumentError {
    throw const GitHubUrlError();
  } on FormatException {
    throw const GitHubUrlError();
  }
}

/// Syntactic URL only. A slash in the suffix can belong to either ref or path.
class GitHubUrl {
  GitHubUrl._(this.owner, this.repo, this._suffix, this.isFile);
  final String owner, repo;
  final List<String> _suffix;
  final bool isFile;
  bool get usesDefaultBranch => _suffix.isEmpty;

  static final _host = RegExp(
    r'^(?:https?://)?(?:www\.)?github\.com/',
    caseSensitive: false,
  );

  factory GitHubUrl.parse(String input) {
    var raw = input.trim().split(RegExp('[?#]')).first;
    if (raw.endsWith('/')) raw = raw.substring(0, raw.length - 1);
    final host = _host.firstMatch(raw);
    final parts = raw.substring(host?.end ?? 0).split('/');
    if (parts.length < 2 || (host == null && parts.length != 2)) {
      throw const GitHubUrlError();
    }
    final owner = parts[0];
    final repo = parts[1].replaceFirst(
      RegExp(r'\.git$', caseSensitive: false),
      '',
    );
    if (!_validRepo(owner, repo)) throw const GitHubUrlError();
    if (parts.length == 2) return GitHubUrl._(owner, repo, const [], false);

    final file = parts[2] == 'blob';
    if ((!file && parts[2] != 'tree') || parts.length < (file ? 5 : 4)) {
      throw const GitHubUrlError();
    }
    final suffix = _decode(parts.skip(3).join('/'));
    if (!isSafeRelativePath(suffix) || (file && !isMarkdown(suffix))) {
      throw const GitHubUrlError();
    }
    return GitHubUrl._(owner, repo, suffix.split('/'), file);
  }

  Iterable<GitHubLocation> get candidates sync* {
    // In a blob URL the final component must always remain a filename.
    for (var i = _suffix.length - (isFile ? 1 : 0); i > 0; i--) {
      yield GitHubLocation(
        owner: owner,
        repo: repo,
        ref: _suffix.take(i).join('/'),
        path: _suffix.skip(i).join('/'),
        isFile: isFile,
      );
    }
  }

  String get cacheKey =>
      '$owner/$repo/${isFile ? "blob" : "tree"}/${_suffix.join("/")}';
}

/// A resolved location. The workspace kind disambiguates folders named *.md.
class GitHubLocation {
  const GitHubLocation({
    required this.owner,
    required this.repo,
    required this.ref,
    this.path = '',
    this.isFile = false,
  });

  final String owner, repo, ref, path;
  final bool isFile;

  static final _location = RegExp(r'^github://([^/]+)/([^/?]+)\?([^#]+)$');

  factory GitHubLocation.parse(String location, {bool? isFile}) {
    final match = _location.firstMatch(location);
    if (match == null || !_validRepo(match[1]!, match[2]!)) {
      throw const GitHubUrlError();
    }
    final Map<String, String> query;
    try {
      query = Uri.splitQueryString(match[3]!);
    } on FormatException {
      throw const GitHubUrlError();
    } on ArgumentError {
      throw const GitHubUrlError();
    }
    final ref = query['ref'], path = query['path'];
    if (ref == null ||
        !isSafeRelativePath(ref) ||
        path == null ||
        (path.isNotEmpty && !isSafeRelativePath(path)) ||
        (isFile == true && !isMarkdown(path))) {
      throw const GitHubUrlError();
    }
    return GitHubLocation(
      owner: match[1]!,
      repo: match[2]!,
      ref: ref,
      path: path,
      isFile: isFile ?? isMarkdown(path),
    );
  }

  factory GitHubLocation.fromRecord(WorkspaceRecord record) =>
      GitHubLocation.parse(record.location, isFile: !record.isFolder);

  static GitHubLocation? tryParse(String location, {bool? isFile}) {
    try {
      return GitHubLocation.parse(location, isFile: isFile);
    } on GitHubUrlError {
      return null;
    }
  }

  GitHubLocation withRef(String value) {
    if (!isSafeRelativePath(value)) throw const GitHubUrlError();
    return GitHubLocation(
      owner: owner,
      repo: repo,
      ref: value,
      path: path,
      isFile: isFile,
    );
  }

  String get display => 'github.com/$owner/$repo';
  String get webUrl => _webUrl(isDirectory: !isFile);

  String webUrlFor(String relPath, {bool isDirectory = false}) {
    if (!isSafeRelativePath(relPath)) {
      throw ArgumentError.value(relPath, 'relPath');
    }
    if (isFile) return webUrl;
    return _webUrl(isDirectory: isDirectory, relPath: relPath);
  }

  String _webUrl({required bool isDirectory, String? relPath}) => Uri(
    scheme: 'https',
    host: 'github.com',
    pathSegments: [
      owner,
      repo,
      isDirectory ? 'tree' : 'blob',
      ...ref.split('/'),
      if (path.isNotEmpty) ...path.split('/'),
      if (relPath != null) ...relPath.split('/'),
    ],
  ).toString();

  String get location =>
      'github://$owner/$repo?ref=${Uri.encodeComponent(ref)}&path=${Uri.encodeComponent(path)}';

  WorkspaceRecord toRecord() => WorkspaceRecord(
    kind: isFile ? WorkspaceKind.file : WorkspaceKind.folder,
    location: location,
    name: isFile
        ? path.split('/').last
        : path.isEmpty
        ? repo
        : '$repo/${path.split('/').last}',
  );
}
