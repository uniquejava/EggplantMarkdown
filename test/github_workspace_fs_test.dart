import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:eggplant_markdown/services/github_api.dart';
import 'package:eggplant_markdown/services/github_cache.dart';
import 'package:eggplant_markdown/services/local_asset_server.dart';
import 'package:eggplant_markdown/services/workspace_fs.dart';
import 'package:flutter_test/flutter_test.dart';

import 'github_fixture.dart';

class _LoopbackHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const docs = GitHubLocation(
    owner: 'org',
    repo: 'book',
    ref: 'main',
    path: 'docs',
  );
  late FakeGitHub server;
  late GitHubApi api;
  late GitHubWorkspaceFs fs;

  setUp(() {
    server = FakeGitHub();
    api = GitHubApi(client: server.client);
    fs = WorkspaceFs.forRecord(
      docs.toRecord(),
      gitHubApi: api,
      gitHubCache: GitHubCache.disabled(),
    ) as GitHubWorkspaceFs;
  });
  tearDown(() => fs.close());

  test('scopes paths to the root, filters Markdown and caches anonymous bytes', () async {
    server.truncated = true;
    expect(await fs.listMarkdownEntries(), ['README.md', 'day 1.markdown']);
    expect(fs.truncated, isTrue);
    expect(await fs.exists('image #1.png'), isTrue);
    expect(await fs.exists('../README.md'), isFalse);
    expect(await fs.exists('docs/README.md'), isFalse);
    expect(await fs.exists('docs'), isFalse);
    await expectLater(
      fs.readBytes('../README.md'),
      throwsA(isA<FileSystemException>()),
    );
    expect(server.requests.map((r) => r.url.toString()), [
      'https://api.github.com/repos/org/book/commits/main',
      'https://api.github.com/repos/org/book/git/trees/${server.commit}?recursive=1',
    ]);
    expect(await fs.readTextFile('day 1.markdown'), '# Day 1');
    expect(
      server.requests.last.url.toString(),
      'https://raw.githubusercontent.com/org/book/${server.commit}/docs/day%201.markdown',
    );
    for (final request in server.requests) {
      expect(request.headers['User-Agent'], 'EggplantMarkdown');
      expect(request.headers['X-GitHub-Api-Version'], '2022-11-28');
      expect(request.headers['Authorization'], isNull);
    }
    final modified = await fs.getLastModified('day 1.markdown');
    expect(modified, greaterThan(0));
    expect(await fs.getLastModified('day 1.markdown'), modified);
    expect(await fs.readBytes('day 1.markdown'), utf8.encode('# Day 1'));
    expect(server.requests, hasLength(3));
  });

  test('authenticated traffic never reaches the raw host and updates on token clear', () async {
    server.private = true;
    api.token = 'good';
    expect(await fs.readTextFile('README.md'), '# Introduction');
    expect(server.requests.last.url.path, '/repos/org/book/git/blobs/bb22');
    expect(
      server.requests.last.headers['Accept'],
      'application/vnd.github.raw',
    );
    for (final request in server.requests) {
      expect(request.url.host, 'api.github.com');
      expect(request.headers['Authorization'], 'Bearer good');
      expect(request.followRedirects, isFalse);
    }
    api.token = null;
    server.private = false;
    await fs.readBytes('image #1.png');
    expect(server.requests.last.url.host, 'raw.githubusercontent.com');
    expect(server.requests.last.headers['Authorization'], isNull);
  });

  test(
    'a new token generation never joins a previous in-flight blob read',
    () async {
      api.token = 'good';
      await fs.readTextFile('README.md');
      final started = Completer<void>();
      final resume = Completer<void>();
      server.intercept = (request) async {
        if (!started.isCompleted && request.url.path.endsWith('/blobs/dd44')) {
          started.complete();
          await resume.future;
        }
        return null;
      };
      final oldRead = expectLater(
        fs.readBytes('image #1.png'),
        throwsA(isA<GitHubRequestCancelled>()),
      );
      await started.future;
      api.token = 'good';
      final newRead = expectLater(
        fs.readBytes('image #1.png'),
        completion(server.blobs['dd44']),
      );
      resume.complete();
      await Future.wait([oldRead, newRead]);
    },
  );

  test('cache clear rejects old blobs, snapshots and URL aliases', () async {
    final root = await Directory.systemTemp.createTemp('github-generation');
    addTearDown(() => root.delete(recursive: true));
    final cache = GitHubCache(directory: root);
    final old = cache.generation;
    final blob = cache.write('old', utf8.encode('old'), generation: old);
    final clear = cache.clear();
    expect(cache.generation, old + 1);
    await Future.wait([blob, clear]);
    final url = GitHubUrl.parse('github.com/org/book/tree/main/docs');
    final alias = 'url:${url.cacheKey}';
    await cache.write('late', utf8.encode('late'), generation: old);
    await cache.saveMetadata(docs.location, {
      'commit': 'late',
    }, generation: old);
    await cache.saveMetadata(alias, {
      'location': docs.location,
    }, generation: old);
    expect(await cache.read('old'), isNull);
    expect(await cache.read('late'), isNull);
    expect(await cache.metadata(docs.location), isNull);
    expect(await cache.metadata(alias), isNull);
    await cache.write('new', utf8.encode('new'), generation: cache.generation);
    expect(await cache.read('new'), utf8.encode('new'));
  });

  test('single file uses basename and never exposes siblings', () async {
    const location = GitHubLocation(
      owner: 'org',
      repo: 'book',
      ref: 'feature/x',
      path: 'docs/day 1.markdown',
      isFile: true,
    );
    final single = GitHubWorkspaceFs(
      location.toRecord(),
      api: api,
      cache: GitHubCache.disabled(),
    );
    expect(await single.listMarkdownEntries(), ['day 1.markdown']);
    expect(await single.exists('README.md'), isFalse);
    expect(await single.readTextFile('day 1.markdown'), '# Day 1');
    expect(server.requests.last.url.pathSegments.last, 'day 1.markdown');
    await expectLater(
      single.readBytes('README.md'),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('strict UTF-8 and failed network reads can be retried', () async {
    server.blobs['cc33'] = [0xff];
    await expectLater(fs.readTextFile('day 1.markdown'), throwsFormatException);
    server.offline = true;
    await expectLater(
      fs.readTextFile('README.md'),
      throwsA(isA<GitHubNetworkError>()),
    );
    server.offline = false;
    expect(await fs.readTextFile('README.md'), '# Introduction');
  });

  test(
    'refresh only fetches a changed tree and reuses unchanged blobs',
    () async {
      await fs.readTextFile('README.md');
      final modified = await fs.getLastModified('README.md');
      final day = await fs.getLastModified('day 1.markdown');
      server.requests.clear();
      expect(await fs.refresh(), isFalse);
      expect(server.requests, hasLength(1));
      server.commit = '1234abcdef';
      server.files['docs/day 1.markdown'] = 'deadbeef';
      server.blobs['deadbeef'] = utf8.encode('# New day');
      expect(await fs.refresh(), isTrue);
      expect(fs.commit, server.commit);
      expect(await fs.getLastModified('README.md'), modified);
      expect(await fs.getLastModified('day 1.markdown'), isNot(day));
      expect(await fs.readTextFile('README.md'), '# Introduction');
      expect(server.requests, hasLength(3));
      expect(await fs.readTextFile('day 1.markdown'), '# New day');
    },
  );

  test('disk blobs survive reopen, snapshots cover offline records and pasted URLs only on network errors', () async {
    final root = await Directory.systemTemp.createTemp('github-cache-test');
    addTearDown(() => root.delete(recursive: true));
    GitHubCache cache() => GitHubCache(directory: root);
    final url = GitHubUrl.parse('github.com/org/book/tree/main/docs');
    final first = await GitHubWorkspaceFs.fromUrl(url, api, cache());
    expect(await first.readTextFile('README.md'), '# Introduction');
    final modified = await first.getLastModified('README.md');
    await first.close();
    expect(
      await File('${root.path}/github-cache/bb22').readAsString(),
      '# Introduction',
    );
    final second = GitHubWorkspaceFs(docs.toRecord(), api: api, cache: cache());
    server.requests.clear();
    expect(await second.readTextFile('README.md'), '# Introduction');
    expect(server.requests, hasLength(2));
    server.offline = true;
    final third = GitHubWorkspaceFs(docs.toRecord(), api: api, cache: cache());
    expect(await third.readTextFile('README.md'), '# Introduction');
    expect(await third.getLastModified('README.md'), modified);
    expect(third.offline, isTrue);
    await expectLater(
      third.readBytes('image #1.png'),
      throwsA(isA<GitHubNetworkError>()),
    );
    await expectLater(third.refresh(), throwsA(isA<GitHubNetworkError>()));
    final fourth = await GitHubWorkspaceFs.fromUrl(url, api, cache());
    expect(await fourth.readTextFile('README.md'), '# Introduction');
    server.offline = false;
    server.error = 401;
    final denied = GitHubWorkspaceFs(docs.toRecord(), api: api, cache: cache());
    await expectLater(denied.initialize(), throwsA(isA<GitHubAuthRequired>()));
  });

  test(
    'LocalAssetServer serves relative images unchanged for GitHub roots',
    () async {
      final assets = LocalAssetServer(() => fs);
      await assets.start();
      addTearDown(assets.close);
      final client = _LoopbackHttp().createHttpClient(null)
        ..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
      final url = assets.mediaBase('README.md').resolve('image%20%231.png');
      final response = await (await client.getUrl(url)).close();
      expect(response.statusCode, 200);
      expect(response.headers.contentType?.mimeType, 'image/png');
      expect(
        await response.expand((data) => data).toList(),
        server.blobs['dd44'],
      );
      expect(server.requests.last.url.pathSegments.last, 'image #1.png');
    },
  );
}
