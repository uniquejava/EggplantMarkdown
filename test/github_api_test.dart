import 'package:eggplant_markdown/domain/models.dart';
import 'package:eggplant_markdown/services/github_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'github_fixture.dart';

void main() {
  group('GitHub URLs', () {
    test('default branch with optional scheme, host, .git and suffix', () {
      for (final value in [
        'https://github.com/Org/book',
        'http://www.github.com/Org/book.git/',
        'github.com/Org/book/',
        'www.github.com/Org/book?tab=readme#start',
        'Org/book',
        ' Org/book.git/?x=1#readme ',
      ]) {
        final url = GitHubUrl.parse(value);
        expect(url.owner, 'Org');
        expect(url.repo, 'book');
        expect(url.usesDefaultBranch, isTrue);
        expect(url.isFile, isFalse);
      }
    });

    test('tree and blob round-trip with escaped paths, kind and ref', () {
      final tree = GitHubUrl.parse(
        'github.com/Org/book.git/tree/dev/guide/how%20to/?x=1#next',
      );
      final sub = tree.candidates.last;
      expect(sub.ref, 'dev');
      expect(sub.path, 'guide/how to');
      expect(sub.toRecord().name, 'book/how to');
      expect(sub.toRecord().kind, WorkspaceKind.folder);
      expect(sub.webUrl, 'https://github.com/Org/book/tree/dev/guide/how%20to');
      expect(sub.display, 'github.com/Org/book');
      final root = GitHubUrl.parse('https://github.com/Org/book/tree/main/')
          .candidates
          .single;
      expect(root.location, 'github://Org/book?ref=main&path=');
      expect(root.toRecord().name, 'book');
      final file = GitHubUrl.parse(
        'https://www.github.com/Org/book/blob/feature/x/docs/C%2B%2B%20%231.MARKDOWN/#top',
      ).candidates.elementAt(1);
      final record = file.toRecord();
      expect(record.kind, WorkspaceKind.file);
      expect(record.name, 'C++ #1.MARKDOWN');
      expect(
        record.location,
        'github://Org/book?ref=feature%2Fx&path=docs%2FC%2B%2B%20%231.MARKDOWN',
      );
      expect(GitHubLocation.fromRecord(record).location, file.location);
      expect(GitHubLocation.parse(record.location).isFile, isTrue);
      expect(GitHubLocation.tryParse('/local/file'), isNull);
      expect(
        GitHubUrl.parse('www.github.com/Org/book/blob/main/é%20x.md')
            .candidates
            .single
            .path,
        'é x.md',
      );
    });

    test(
      'rejects other origins, malformed roots, escapes and non-Markdown blobs',
      () {
        for (final input in [
          '',
          'github.com',
          'github.com/org',
          'org/',
          'org/book/tree/main',
          'https://gitlab.com/org/book',
          'ftp://github.com/org/book',
          'https://github.com.evil.org/org/book',
          'https://user@github.com/org/book',
          'github.com/org//book',
          'github.com/org/.git',
          'org/..',
          'github.com/org/book/issues/1',
          'github.com/org/book/tree/',
          'github.com/org/book/blob/main',
          'github.com/org/book/blob/main/a.txt',
          'github.com/org/book/blob/main/%2e%2e/doc.md',
          'github.com/org/book/tree/main/%ZZ',
          'github.com/org/book/tree/main/%00',
          'github.com/org/book/tree/main/a%5Cb',
        ]) {
          expect(
            () => GitHubUrl.parse(input),
            throwsA(isA<GitHubUrlError>()),
            reason: input,
          );
        }
      },
    );

    for (final kind in ['tree', 'blob']) {
      test('resolves the longest existing slash ref for $kind', () async {
        final calls = <String>[];
        final api = GitHubApi(
          client: MockClient((request) async {
            final ref = request.url.pathSegments.last;
            calls.add(ref);
            expect(request.headers['Accept'], 'application/vnd.github.sha');
            return ref == 'feature/x'
                ? http.Response('abc1234\n', 200)
                : http.Response('', 404);
          }),
        );
        final suffix = kind == 'tree' ? '' : '/start.md';
        final result = await api.resolve(
          GitHubUrl.parse('github.com/org/book/$kind/feature/x/docs$suffix'),
        );
        expect(calls, ['feature/x/docs', 'feature/x']);
        expect(result.commit, 'abc1234');
        expect(result.location.ref, 'feature/x');
        expect(result.location.path, 'docs$suffix');
      });
    }
  });

  group('GitHub API responses', () {
    test('pagination stays on the GitHub API and stops after five pages', () async {
      var pages = 0;
      final requests = <http.Request>[];
      final api = GitHubApi(
        token: 'good',
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/repos/org/book') {
            return jsonResponse({'default_branch': 'develop'});
          }
          pages++;
          return jsonResponse(
            [
              {'name': 'release/$pages'},
            ],
            headers: {
              'Link':
                  '<https://example.org/branches?page=${pages + 1}>; rel="next"',
            },
          );
        }),
      );
      final names = await api.branches(
        const GitHubLocation(owner: 'org', repo: 'book', ref: 'main'),
      );
      expect(names, ['develop', for (var i = 1; i <= 5; i++) 'release/$i']);
      expect(pages, 5);
      expect(requests.every((r) => r.url.host == 'api.github.com'), isTrue);
      expect(requests.last.url.queryParameters['page'], '5');
    });

    for (final (code, error, signedError) in [
      (401, isA<GitHubAuthRequired>(), isA<GitHubTokenInvalid>()),
      (403, isA<GitHubAuthRequired>(), isA<GitHubNotFound>()),
      (404, isA<GitHubAuthRequired>(), isA<GitHubNotFound>()),
      (429, isA<GitHubRateLimited>(), isA<GitHubRateLimited>()),
      (503, isA<GitHubNetworkError>(), isA<GitHubNetworkError>()),
    ]) {
      test('maps $code with and without token', () async {
        final api = GitHubApi(
          client: MockClient((_) async => http.Response('', code)),
        );
        final url = GitHubUrl.parse('org/book');
        await expectLater(api.resolve(url), throwsA(error));
        api.token = 'good';
        await expectLater(api.resolve(url), throwsA(signedError));
      });
    }
    test('primary and secondary limits stop ref probes immediately', () async {
      for (final primary in [true, false]) {
        var count = 0;
        final api = GitHubApi(
          client: MockClient((_) async {
            count++;
            return http.Response(
              primary ? '' : 'secondary rate limit',
              403,
              headers: {
                if (primary) 'X-RateLimit-Remaining': '0',
                'x-ratelimit-reset': '1711111111',
              },
            );
          }),
        );
        await expectLater(
          api.resolve(GitHubUrl.parse('github.com/org/book/tree/a/b/c')),
          throwsA(
            isA<GitHubRateLimited>().having(
              (e) => e.reset?.millisecondsSinceEpoch,
              'reset',
              1711111111000,
            ),
          ),
        );
        expect(count, 1);
      }
    });

    test(
      'validates a candidate on /user without replacing current credentials',
      () async {
        final server = FakeGitHub();
        final api = GitHubApi(client: server.client);
        expect(await api.validate('good'), 'reader');
        expect(
          server.requests.single.url.toString(),
          'https://api.github.com/user',
        );
        expect(server.requests.single.headers['Authorization'], 'Bearer good');
        await expectLater(
          api.validate('bad'),
          throwsA(isA<GitHubTokenInvalid>()),
        );
        expect(api.hasToken, isFalse);
      },
    );
  });
}
