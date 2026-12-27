import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../domain/models.dart';
import 'github_errors.dart';
import 'github_location.dart';

export 'github_errors.dart';
export 'github_location.dart';

class _Credentials {
  _Credentials(this.token);
  String? token;
  int generation = 0;
}

class GitHubApi {
  GitHubApi({this._client, String? token})
    : _ownsClient = _client == null,
      _credentials = _Credentials(token);

  /// Share credential changes and the HTTP client, but scope anonymous
  /// fallback to the workspace that proved it can be read publicly.
  GitHubApi.forWorkspace(GitHubApi parent)
    : _client = parent._client ??= http.Client(),
      _ownsClient = false,
      _credentials = parent._credentials;

  http.Client? _client;
  final bool _ownsClient;
  final _Credentials _credentials;
  int? _anonymousGeneration;
  void Function()? onAnonymousFallback;
  bool get anonymousFallback => _anonymousGeneration == tokenGeneration;
  int get tokenGeneration => _credentials.generation;
  set token(String? value) {
    _credentials.token = value;
    _credentials.generation++;
  }

  bool get hasToken => _credentials.token?.isNotEmpty == true;

  void close() {
    if (_ownsClient) _client?.close();
  }

  GitHubException get missing =>
      hasToken ? const GitHubNotFound() : const GitHubAuthRequired();

  Map<String, String> _headers(http.Response response) => response.headers.map(
    (name, value) => MapEntry(name.toLowerCase(), value),
  );

  Future<http.Response> _get(
    List<String> segments, {
    String accept = 'application/vnd.github+json',
    Map<String, String>? query,
    String? validationToken,
    List<String>? rawPath,
    bool anonymous = false,
    bool probe = false,
  }) async {
    final version = tokenGeneration;
    final token =
        validationToken ??
        (anonymous || anonymousFallback ? null : _credentials.token);
    final authenticated = token != null && token.isNotEmpty;
    final raw = !authenticated && rawPath != null;
    final uri = Uri(
      scheme: 'https',
      host: raw ? 'raw.githubusercontent.com' : 'api.github.com',
      pathSegments: raw ? rawPath : segments,
      queryParameters: query,
    );
    final request = http.Request('GET', uri)
      ..followRedirects = !authenticated
      ..headers.addAll({
        'User-Agent': 'EggplantMarkdown',
        'X-GitHub-Api-Version': '2022-11-28',
        'Accept': raw ? '*/*' : accept,
        if (authenticated) 'Authorization': 'Bearer $token',
      });
    final http.Response response;
    try {
      response = await (_client ??= http.Client())
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const GitHubNetworkError();
    } on http.ClientException {
      throw const GitHubNetworkError();
    } on IOException {
      throw const GitHubNetworkError();
    }
    if (validationToken == null && version != tokenGeneration) {
      throw const GitHubRequestCancelled();
    }
    final code = response.statusCode;
    if (code == 200) return response;
    if (code == 401) {
      if (!authenticated) throw const GitHubAuthRequired();
      if (validationToken != null) throw const GitHubTokenInvalid();
      try {
        final retry = await _get(
          segments,
          accept: accept,
          query: query,
          rawPath: rawPath,
          probe: probe,
          anonymous: true,
        );
        if (version != tokenGeneration) throw const GitHubRequestCancelled();
        if (!anonymousFallback) {
          _anonymousGeneration = version;
          onAnonymousFallback?.call();
        }
        return retry;
      } on GitHubException {
        throw const GitHubTokenInvalid();
      }
    }
    final headers = _headers(response);
    if (code == 429 ||
        (code == 403 &&
            (headers['x-ratelimit-remaining'] == '0' ||
                headers.containsKey('retry-after') ||
                response.body.toLowerCase().contains('rate limit')))) {
      final reset = int.tryParse(headers['x-ratelimit-reset'] ?? '');
      final retry = int.tryParse(headers['retry-after'] ?? '');
      throw GitHubRateLimited(
        reset != null
            ? DateTime.fromMillisecondsSinceEpoch(reset * 1000, isUtc: true)
            : retry != null
            ? DateTime.now().toUtc().add(Duration(seconds: retry))
            : null,
      );
    }
    // GitHub can return either 404 or 422 for a nonexistent commit.
    if (probe && (code == 404 || code == 422)) return response;
    if (code == 404 && rawPath != null) throw const GitHubPathNotFound();
    if (code == 403 || code == 404 || code == 422 || code == 409) {
      throw authenticated ? const GitHubNotFound() : const GitHubAuthRequired();
    }
    throw const GitHubNetworkError();
  }

  dynamic _json(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const GitHubNetworkError();
    }
  }

  Future<String> validate(String token) async {
    if (token.isEmpty || token.contains(RegExp(r'[^!-~]'))) {
      throw const GitHubTokenInvalid();
    }
    final result = _json(await _get(['user'], validationToken: token));
    if (result case {'login': String login} when login.isNotEmpty) return login;
    throw const GitHubNetworkError();
  }

  Future<String> _defaultBranch(String owner, String repo) async {
    final result = _json(await _get(['repos', owner, repo]));
    if (result case {'default_branch': String ref} when ref.isNotEmpty) {
      return ref;
    }
    throw const GitHubNetworkError();
  }

  Future<({GitHubLocation location, String commit})> resolve(
    GitHubUrl url,
  ) async {
    if (url.usesDefaultBranch) {
      final ref = await _defaultBranch(url.owner, url.repo);
      final location = GitHubLocation(
        owner: url.owner,
        repo: url.repo,
        ref: ref,
      );
      return (location: location, commit: await commit(location));
    }
    for (final location in url.candidates) {
      final sha = await _commit(location, probe: true);
      if (sha != null) return (location: location, commit: sha);
    }
    // A negative ref probe can be a valid intermediate step for a slash ref.
    // If none resolved, the anonymous retry did not establish public access.
    if (anonymousFallback) throw const GitHubTokenInvalid();
    throw missing;
  }

  Future<String> commit(GitHubLocation location) async =>
      (await _commit(location))!;

  Future<String?> _commit(GitHubLocation location, {bool probe = false}) async {
    final response = await _get(
      ['repos', location.owner, location.repo, 'commits', location.ref],
      accept: 'application/vnd.github.sha',
      probe: probe,
    );
    if (response.statusCode != 200) return null;
    final sha = response.body.trim();
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(sha)) {
      throw const GitHubNetworkError();
    }
    return sha;
  }

  Future<Json> tree(GitHubLocation location, String commit) async {
    final result = _json(
      await _get(
        ['repos', location.owner, location.repo, 'git', 'trees', commit],
        query: {'recursive': '1'},
      ),
    );
    if (result is! Json || result['tree'] is! List) {
      throw const GitHubNetworkError();
    }
    return result;
  }

  Future<Uint8List> blob(
    GitHubLocation location,
    String commit,
    String path,
    String sha,
  ) async {
    final response = await _get(
      ['repos', location.owner, location.repo, 'git', 'blobs', sha],
      accept: 'application/vnd.github.raw',
      rawPath: [location.owner, location.repo, commit, ...path.split('/')],
    );
    return response.bodyBytes;
  }

  Future<List<String>> branches(GitHubLocation location) async {
    final first = await _defaultBranch(location.owner, location.repo);
    final names = {first};
    var query = {'per_page': '100'};
    for (var i = 0; i < 5; i++) {
      final response = await _get([
        'repos',
        location.owner,
        location.repo,
        'branches',
      ], query: query);
      final result = _json(response);
      if (result is! List) throw const GitHubNetworkError();
      for (final item in result) {
        if (item case {'name': String name}) names.add(name);
      }
      final next = RegExp(r'<([^>]+)>;\s*rel="next"')
          .firstMatch(_headers(response)['link'] ?? '')?[1];
      if (next == null) break;
      // Only take pagination parameters. Never send credentials to a Link host.
      final params = Uri.tryParse(next)?.queryParameters;
      if (params == null || params.isEmpty) break;
      query = {...params, 'per_page': '100'};
    }
    return names.toList();
  }
}
