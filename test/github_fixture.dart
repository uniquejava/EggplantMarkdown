import 'dart:convert';
import 'dart:io';

import 'package:eggplant_markdown/services/github_token_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class MemoryGitHubTokenStore implements GitHubTokenStore {
  MemoryGitHubTokenStore([this.value]);
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String? token) async => value = token;
}

http.Response jsonResponse(
  Object data, {
  Map<String, String> headers = const {},
}) => http.Response.bytes(utf8.encode(jsonEncode(data)), 200, headers: headers);

class FakeGitHub {
  late final client = MockClient(_handle);
  final requests = <http.Request>[];
  bool private = false, offline = false, truncated = false;
  String commit = 'abc123456789';
  final refs = {'main', 'feature/x', 'other'};
  final files = {
    'README.md': 'aa11',
    'docs/README.md': 'bb22',
    'docs/day 1.markdown': 'cc33',
    'docs/image #1.png': 'dd44',
    'docs/build/b.md': 'ee55',
    'docs/node_modules/a.md': 'ff66',
    'docs/.hidden/notes.md': 'ab77',
    'docs2/ignored.MD': 'cd88',
  };
  final blobs = <String, List<int>>{
    'aa11': utf8.encode('# Repository'),
    'bb22': utf8.encode('# Introduction'),
    'cc33': utf8.encode('# Day 1'),
    'dd44': [137, 80, 78, 71],
    'cd88': utf8.encode('# Other'),
  };
  int? error;
  int? blobError;
  Future<http.Response?> Function(http.Request)? intercept;

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    final response = await intercept?.call(request);
    if (response != null) return response;
    if (offline) throw const SocketException('offline');
    final token = request.headers['Authorization'];
    final url = request.url;
    final segments = url.pathSegments;
    if (url.path == '/user') {
      return token == 'Bearer good'
          ? jsonResponse({'login': 'reader'})
          : http.Response('', 401);
    }
    if (error != null) return http.Response('', error!);
    if (private && token != 'Bearer good') return http.Response('', 404);
    if (url.host == 'api.github.com') {
      switch (segments) {
        case ['repos', 'org', 'book']:
          return jsonResponse({'default_branch': 'main'});
        case ['repos', 'org', 'book', 'commits', final ref]:
          return refs.contains(ref)
              ? http.Response(commit, 200)
              : http.Response('', 422);
        case ['repos', 'org', 'book', 'git', 'trees', final sha]
            when sha == commit:
          return jsonResponse({
            'truncated': truncated,
            'tree': [
              {'type': 'tree', 'path': 'docs', 'sha': 'aaa'},
              for (final file in files.entries)
                {
                  'type': 'blob',
                  'path': file.key,
                  'sha': file.value,
                  'size': blobs[file.value]?.length ?? 0,
                },
            ],
          });
        case ['repos', 'org', 'book', 'git', 'blobs', final sha]:
          return _blob(sha);
        case ['repos', 'org', 'book', 'branches']:
          if (url.queryParameters['page'] == '2') {
            return jsonResponse([
              {'name': 'other'},
            ]);
          }
          return jsonResponse(
            [
              {'name': 'feature/x'},
              {'name': 'main'},
            ],
            headers: {
              'link': '<https://api.github.com/repos/org/book/branches?per_page=100&page=2>; rel="next"',
            },
          );
      }
    } else if (url.host == 'raw.githubusercontent.com' &&
        segments[2] == commit) {
      return _blob(files[segments.skip(3).join('/')]);
    }
    return http.Response('', 404);
  }

  http.Response _blob(String? sha) {
    if (blobError != null) return http.Response('', blobError!);
    final data = blobs[sha];
    return data == null
        ? http.Response('', 404)
        : http.Response.bytes(data, 200);
  }
}
