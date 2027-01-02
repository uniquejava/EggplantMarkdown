import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:eggplant_markdown/domain/models.dart';
import 'package:eggplant_markdown/services/github_cache.dart';
import 'package:eggplant_markdown/services/github_errors.dart';
import 'package:eggplant_markdown/services/local_asset_server.dart';
import 'package:eggplant_markdown/services/persistence_store.dart';
import 'package:eggplant_markdown/services/workspace_fs.dart';
import 'package:eggplant_markdown/state/reader_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'github_fixture.dart';

class _LoopbackHttp extends HttpOverrides {}

class _Bridge implements ReaderBridge {
  @override
  Future<ReadingState?> capture() async =>
      ReadingState(blockIndex: 7, scrollRatio: .42);
  @override
  Future<bool> scrollToHeading(String id) async => true;
  @override
  void find(String action, [String? query]) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeGitHub server;
  late MemoryGitHubTokenStore tokens;
  late PersistenceStore store;
  late ReaderController reader;
  const url = 'https://github.com/org/book/tree/main/docs';

  ReaderController controller({
    GitHubCache? cache,
    Future<bool> Function(Uri)? launchExternalUrl,
  }) {
    final reader = ReaderController(
      store,
      httpClient: server.client,
      tokenStore: tokens,
      gitHubCache: cache ?? GitHubCache.disabled(),
      launchExternalUrl: launchExternalUrl,
    );
    addTearDown(reader.dispose);
    return reader;
  }

  Future<GitHubCache> diskCache() async {
    final root = await Directory.systemTemp.createTemp('reader-github');
    addTearDown(() => root.delete(recursive: true));
    return GitHubCache(directory: root);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await PersistenceStore.open();
    server = FakeGitHub();
    tokens = MemoryGitHubTokenStore();
    reader = controller();
  });

  group('GitHubLocation.webUrlFor', () {
    const root = GitHubLocation(owner: 'org', repo: 'book', ref: 'main');
    const subfolder = GitHubLocation(
      owner: 'org',
      repo: 'book',
      ref: 'feature/x',
      path: 'docs/第 1 章',
    );
    const single = GitHubLocation(
      owner: 'org',
      repo: 'book',
      ref: 'feature/x',
      path: 'docs/day 1.md',
      isFile: true,
    );

    test('repository nodes use blob for files and tree for folders', () {
      expect(
        root.webUrlFor('docs/intro.md'),
        'https://github.com/org/book/blob/main/docs/intro.md',
      );
      expect(root.webUrlFor('docs', isDirectory: true), url);
    });

    test(
      'subfolder URLs preserve branch slashes and encode path segments once',
      () {
        const prefix = 'feature/x/docs/%E7%AC%AC%201%20%E7%AB%A0';
        expect(
          subfolder.webUrlFor('notes/中 #1.md'),
          'https://github.com/org/book/blob/$prefix/notes/%E4%B8%AD%20%231.md',
        );
        expect(
          subfolder.webUrlFor('notes/a b', isDirectory: true),
          'https://github.com/org/book/tree/$prefix/notes/a%20b',
        );
      },
    );

    test('a single file uses the workspace URL without repeating its name', () {
      expect(single.webUrlFor('day 1.md'), single.webUrl);
      expect(
        single.webUrl,
        'https://github.com/org/book/blob/feature/x/docs/day%201.md',
      );
    });

    test('unsafe paths are rejected before the single-file shortcut', () {
      for (final location in [root, subfolder, single]) {
        for (final path in ['', '/absolute', '../outside', 'a//b', r'a\b']) {
          expect(() => location.webUrlFor(path), throwsArgumentError);
        }
      }
    });
  });

  test(
    'GitHub nodes open and copy web URLs without fetching content',
    () async {
      final previous = debugDefaultTargetPlatformOverride;
      addTearDown(() => debugDefaultTargetPlatformOverride = previous);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final opened = <Uri>[];
      final local = controller(
        launchExternalUrl: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      await local.openGitHub('org/book');
      final docs = local.tree.singleWhere((node) => node.relPath == 'docs');
      final article = docs.children.singleWhere(
        (node) => node.relPath == 'docs/day 1.markdown',
      );
      const fileUrl =
          'https://github.com/org/book/blob/main/docs/day%201.markdown';
      final copied = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        expect(call.method, 'Clipboard.setData');
        copied.add(call.arguments['text'] as String);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      server.requests.clear();
      expect(local.canRevealInFileManager, isFalse);
      expect(local.canCopyLocalPath, isFalse);
      expect(await local.revealNodeInFileManager(article), isFalse);
      expect(await local.copyNodeLocalPath(article), isFalse);
      expect(local.gitHubWebUrlFor(docs), url);
      expect(local.gitHubWebUrlFor(article), fileUrl);
      expect(await local.openNodeOnGitHub(docs), isTrue);
      expect(await local.openNodeOnGitHub(article), isTrue);
      await local.openLink('https://example.org/page');
      expect(await local.copyNodeGitHubUrl(article), isTrue);
      expect(local.message, '已复制 GitHub 链接');
      await local.copyNodeRelativePath(article);
      expect(local.message, '已复制相对路径');
      expect(server.requests, isEmpty);
      await local.home();
      expect(local.gitHubWebUrlFor(docs), isNull);
      expect(await local.openNodeOnGitHub(docs), isFalse);
      expect(await local.copyNodeGitHubUrl(docs), isFalse);
      expect(opened.map((uri) => uri.toString()), [
        url,
        fileUrl,
        'https://example.org/page',
      ]);
      expect(copied, [fileUrl, 'docs/day 1.markdown']);
    },
  );

  test(
    'GitHub launch failures report the URL for false and thrown errors',
    () async {
      var shouldThrow = false;
      final local = controller(
        launchExternalUrl: (_) async {
          if (shouldThrow) throw PlatformException(code: 'launch');
          return false;
        },
      );
      await local.openGitHub(url);
      final node = local.tree.firstWhere((node) => node.relPath == 'README.md');
      const error = '无法打开：https://github.com/org/book/blob/main/docs/README.md';
      expect(await local.openNodeOnGitHub(node), isFalse);
      expect(local.message, error);
      local.dismissStatus();
      shouldThrow = true;
      expect(await local.openNodeOnGitHub(node), isFalse);
      expect(local.message, error);
    },
  );

  test(
    'root open uses the default branch once and resume stays offline',
    () async {
      await reader.openGitHub('org/book');
      expect(reader.isGitHub, isTrue);
      expect(reader.gitHub?.display, 'github.com/org/book');
      expect(reader.gitHub?.ref, 'main');
      expect(reader.gitHubCommit, 'abc1234');
      expect(reader.title, 'Repository');
      expect(reader.recent.single.location, 'github://org/book?ref=main&path=');
      expect(reader.recent.single.documentCount, 4);
      expect(
        server.requests.where((r) => r.url.path.contains('/commits/')),
        hasLength(1),
      );
      await reader.openDocument('docs/day 1.markdown');
      final revision = reader.revision;
      server.requests.clear();
      await reader.checkCurrentFileUpdated();
      expect(server.requests, isEmpty);
      expect(reader.revision, revision);
      await reader.home();
      expect(reader.isGitHub, isFalse);
      expect(reader.gitHubCommit, isNull);
      await reader.openWorkspace(reader.recent.single);
      expect(reader.relPath, 'docs/day 1.markdown');
      expect(reader.title, 'Day 1');
    },
  );

  test(
    'resume only reloads the current document when changed bytes are cached',
    () async {
      await reader.openGitHub(url);
      final source = reader.fs! as GitHubWorkspaceFs;
      server.commit = '7abcde123456';
      server.files['docs/README.md'] = '7777';
      server.blobs['7777'] = utf8.encode('# Cached change');
      await source.refresh();
      server.requests.clear();
      await reader.checkCurrentFileUpdated();
      expect(reader.title, 'Introduction');
      expect(server.requests, isEmpty);
      await source.readBytes('README.md');
      server.requests.clear();
      await reader.checkCurrentFileUpdated();
      expect(reader.title, 'Cached change');
      expect(server.requests, isEmpty);
    },
  );

  test('a blob workspace can be opened directly and from recents', () async {
    await reader.openGitHub(
      'github.com/org/book/blob/feature/x/docs/day%201.markdown',
    );
    expect(reader.gitHub?.ref, 'feature/x');
    expect(reader.gitHub?.isFile, isTrue);
    expect(reader.workspace?.name, 'day 1.markdown');
    expect(reader.relPath, 'day 1.markdown');
    expect(reader.content, '# Day 1');
    expect(reader.tree, hasLength(1));
    await reader.home();
    await reader.initialize();
    expect(reader.title, 'Day 1');
  });

  test('auth action requests a token, validation retries the pending URL and persists only login', () async {
    server.private = true;
    await reader.openGitHub('org/book');
    expect(reader.atHome, isTrue);
    expect(reader.message, '仓库不存在或需要授权访问');
    expect(reader.lastGitHubError, reader.message);
    expect(reader.hasPendingGitHubRetry, isTrue);
    expect(reader.actionLabel, '填写 Token');
    expect(reader.tokenRequest.value, 0);
    reader.messageAction!();
    expect(reader.tokenRequest.value, 1);
    reader.dismissStatus();
    expect(reader.lastGitHubError, isNull);
    expect(reader.hasPendingGitHubRetry, isTrue);
    expect(await reader.setGitHubToken('bad'), isFalse);
    expect(tokens.value, isNull);
    expect(reader.atHome, isTrue);
    expect(await reader.setGitHubToken(' good '), isTrue);
    expect(tokens.value, 'good');
    expect(reader.message, '已连接 GitHub 账号 reader');
    expect(reader.gitHubLogin, 'reader');
    expect(reader.hasGitHubToken, isTrue);
    expect(reader.title, 'Repository');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('github.login'), 'reader');
    expect(prefs.getKeys().map(prefs.get).join(' '), isNot(contains('good')));
    final restored = controller();
    await restored.initialize();
    expect(restored.gitHubLogin, 'reader');
    expect(restored.hasGitHubToken, isTrue);
    expect(restored.title, 'Repository');
    expect(await restored.setGitHubToken('bad'), isFalse);
    expect(tokens.value, 'good');
    expect(await restored.setGitHubToken(' '), isTrue);
    expect(tokens.value, isNull);
    expect(restored.gitHubLogin, isNull);
    expect(restored.hasGitHubToken, isFalse);
    expect(store.gitHubLogin, isNull);
    expect(restored.message, '已移除 GitHub Token');
  });

  test('removing a token revokes cached private documents and media', () async {
    final cache = await diskCache();
    final local = controller(cache: cache);
    server.private = true;
    expect(await local.setGitHubToken('good'), isTrue);
    await local.openGitHub(url);
    final source = local.fs! as GitHubWorkspaceFs;
    final other = local.openFs(source.record) as GitHubWorkspaceFs;
    addTearDown(other.close);
    expect(await other.readTextFile('README.md'), '# Introduction');
    final assets = LocalAssetServer(() => local.fs);
    await assets.start();
    addTearDown(assets.close);
    final client = _LoopbackHttp().createHttpClient(null)
      ..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    final image = assets.mediaBase('README.md').resolve('image%20%231.png');
    Future<int> getImage() async {
      final response = await (await client.getUrl(image)).close();
      await response.drain<void>();
      return response.statusCode;
    }

    expect(await getImage(), 200);
    expect(await cache.read('dd44'), isNotNull);
    expect(await cache.metadata(source.record.location), isNotNull);
    expect(await local.setGitHubToken(null), isTrue);
    expect(local.atHome, isTrue);
    expect(local.fs, isNull);
    expect(local.content, isEmpty);
    expect(await getImage(), 404);
    expect(await cache.read('dd44'), isNull);
    expect(await cache.read('bb22'), isNull);
    expect(await cache.metadata(source.record.location), isNull);
    for (final workspace in [source, other]) {
      await expectLater(
        workspace.readTextFile('README.md', cachedOnly: true),
        throwsA(isA<Exception>()),
      );
    }
  });

  test('a late refresh cannot undo token removal', () async {
    final cache = await diskCache();
    final local = controller(cache: cache);
    server.private = true;
    await local.setGitHubToken('good');
    await local.openGitHub(url);
    final location = local.workspace!.location;
    server.commit = 'changed';
    server.files['docs/README.md'] = 'newblob';
    server.blobs['newblob'] = utf8.encode('# Private update');
    final started = Completer<void>();
    final resume = Completer<void>();
    server.intercept = (request) async {
      if (request.url.path.endsWith('/blobs/newblob')) {
        started.complete();
        await resume.future;
      }
      return null;
    };

    final refresh = local.refreshGitHub();
    await started.future;
    await local.setGitHubToken(null);
    final homeDuringRefresh = local.atHome;
    final message = local.message;
    resume.complete();
    await refresh;
    expect(await cache.read('newblob'), isNull);
    expect(await cache.metadata(location), isNull);
    expect(homeDuringRefresh, isTrue);
    expect(local.atHome, isTrue);
    expect(local.content, isEmpty);
    expect(local.message, message);
    expect(local.busy, isFalse);
  });

  test('a superseded validation cannot overwrite a newer token', () async {
    final started = Completer<void>();
    final resume = Completer<void>();
    server.intercept = (request) async {
      if (request.headers['Authorization'] == 'Bearer slow') {
        started.complete();
        await resume.future;
        return jsonResponse({'login': 'first'});
      }
      return null;
    };
    final previous = reader.setGitHubToken('slow');
    await started.future;
    expect(await reader.setGitHubToken('good'), isTrue);
    resume.complete();
    expect(await previous, isFalse);
    expect(tokens.value, 'good');
    expect(store.gitHubLogin, 'reader');
    expect(reader.gitHubLogin, 'reader');
  });

  test(
    'only a known same-account token replacement keeps a workspace',
    () async {
      final cache = await diskCache();
      final local = controller(cache: cache);
      tokens.value = 'good';
      await local.initialize();
      await local.openGitHub(url);
      expect(local.gitHubLogin, isNull);
      await local.setGitHubToken('good');
      expect(local.atHome, isTrue);
      expect(await cache.read('bb22'), isNull);

      await local.openGitHub(url);
      server.intercept = (request) async {
        if (request.url.path != '/user') return null;
        return jsonResponse({
          'login': request.headers['Authorization'] == 'Bearer renewed'
              ? 'reader'
              : 'another',
        });
      };
      await local.setGitHubToken('renewed');
      expect(local.isGitHub, isTrue);
      expect(await cache.read('bb22'), isNotNull);
      await local.setGitHubToken('replacement');
      expect(local.gitHubLogin, 'another');
      expect(local.atHome, isTrue);
      expect(await cache.read('bb22'), isNull);
    },
  );

  test(
    'an expired PAT falls back anonymously for just the public workspace',
    () async {
      tokens.value = 'expired';
      await reader.initialize();
      server.intercept = (request) async =>
          request.headers['Authorization'] == 'Bearer expired'
          ? http.Response('', 401)
          : null;
      expect(await reader.openGitHub('org/book'), isTrue);
      expect(reader.title, 'Repository');
      expect(reader.message, 'GitHub Token 已失效，请重新填写');
      expect(reader.lastGitHubError, isNull);
      expect(reader.hasPendingGitHubRetry, isFalse);
      expect(reader.actionLabel, '填写 Token');
      reader.messageAction!();
      expect(reader.tokenRequest.value, 1);
      expect(tokens.value, 'expired');
      await reader.fs!.readBytes('docs/image #1.png');
      await reader.listGitHubBranches();
      expect(server.requests.first.headers['Authorization'], 'Bearer expired');
      expect(server.requests[1].url, server.requests.first.url);
      expect(
        server.requests
            .skip(1)
            .every((r) => !r.headers.containsKey('Authorization')),
        isTrue,
      );
      expect(
        server.requests.where((r) => r.url.host == 'raw.githubusercontent.com'),
        hasLength(5),
      );

      server.requests.clear();
      server.private = true;
      expect(await reader.openGitHub('org/book'), isFalse);
      expect(server.requests.first.headers['Authorization'], 'Bearer expired');
      expect(server.requests, hasLength(2));
      expect(reader.message, 'GitHub Token 已失效，请重新填写');
      expect(reader.title, 'Repository');
    },
  );

  test(
    'a PAT expiring during media loading switches subsequent reads to raw',
    () async {
      await reader.setGitHubToken('good');
      await reader.openGitHub(url);
      server.requests.clear();
      server.intercept = (request) async =>
          request.headers.containsKey('Authorization')
          ? http.Response('', 401)
          : null;
      expect(await reader.fs!.readBytes('image #1.png'), server.blobs['dd44']);
      expect(server.requests.first.url.path, '/repos/org/book/git/blobs/dd44');
      expect(server.requests.last.url.host, 'raw.githubusercontent.com');
      expect(server.requests.last.headers['Authorization'], isNull);
      expect(reader.message, 'GitHub Token 已失效，请重新填写');
      expect(reader.actionLabel, '填写 Token');
      await reader.listGitHubBranches();
      expect(
        server.requests
            .skip(1)
            .every((r) => !r.headers.containsKey('Authorization')),
        isTrue,
      );
    },
  );

  test(
    'expired credentials on recent open can be replaced without a local picker',
    () async {
      await reader.openGitHub(url);
      await reader.home();
      tokens.value = 'expired';
      server.error = 401;
      await reader.initialize();
      expect(reader.message, 'GitHub Token 已失效，请重新填写');
      expect(reader.actionLabel, '填写 Token');
      reader.messageAction!();
      server.error = null;
      expect(await reader.setGitHubToken('good'), isTrue);
      expect(reader.title, 'Introduction');
      expect(reader.gitHub?.path, 'docs');
      await reader.home();
      server.error = 404;
      await reader.openWorkspace(reader.recent.single);
      expect(reader.message, '找不到该仓库、分支或文件，或 Token 未授权访问此仓库');
      expect(reader.actionLabel, '填写 Token');
    },
  );

  test('cancelling the token prompt discards its automatic retry', () async {
    server.private = true;
    await reader.openGitHub('org/book');
    reader.messageAction!();
    reader.cancelGitHubTokenRequest();
    server.requests.clear();
    expect(await reader.setGitHubToken('good'), isTrue);
    expect(reader.atHome, isTrue);
    expect(server.requests.single.url.path, '/user');
  });

  test(
    'branch failures propagate without replacing the pending auth retry',
    () async {
      await reader.openGitHub('org/book');
      server.private = true;
      await reader.openGitHub(url);
      final action = reader.messageAction;
      await expectLater(
        reader.listGitHubBranches(),
        throwsA(isA<GitHubAuthRequired>()),
      );
      expect(reader.messageAction, same(action));
      await reader.setGitHubToken('good');
      expect(reader.gitHub?.path, 'docs');
    },
  );

  test(
    'a pending branch retry keeps its target across an account change',
    () async {
      server.intercept = (request) async =>
          request.url.path == '/user' ? jsonResponse({'login': 'first'}) : null;
      await reader.setGitHubToken('first');
      await reader.openGitHub(url);
      await reader.openDocument('day 1.markdown');
      server.intercept = null;
      server.private = true;
      await reader.switchGitHubBranch('other');
      expect(reader.actionLabel, '填写 Token');
      await reader.setGitHubToken('good');
      expect(reader.gitHub?.ref, 'other');
      expect(reader.relPath, 'day 1.markdown');
    },
  );

  test(
    'a branch list completed after changing workspace is discarded',
    () async {
      await reader.openGitHub('org/book');
      final started = Completer<void>();
      final resume = Completer<void>();
      server.intercept = (request) async {
        if (request.url.path == '/repos/org/book') {
          started.complete();
          await resume.future;
        }
        return null;
      };
      final result = reader.listGitHubBranches();
      await started.future;
      await reader.openGitHub(url);
      resume.complete();
      expect(await result, isEmpty);
      expect(reader.message, isNull);
    },
  );

  test(
    'branch pagination, preserving relative path and fallback when removed',
    () async {
      await reader.openGitHub(url);
      expect(await reader.listGitHubBranches(), ['main', 'feature/x', 'other']);
      expect(server.requests.last.url.queryParameters, {
        'page': '2',
        'per_page': '100',
      });
      await reader.openDocument('day 1.markdown');
      await reader.switchGitHubBranch('feature/x');
      expect(reader.relPath, 'day 1.markdown');
      expect(reader.gitHub?.ref, 'feature/x');
      expect(reader.gitHub?.path, 'docs');
      expect(
        reader.workspace?.location,
        'github://org/book?ref=feature%2Fx&path=docs',
      );
      server.files.remove('docs/day 1.markdown');
      await reader.switchGitHubBranch('other');
      expect(reader.relPath, 'README.md');
      expect(reader.title, 'Introduction');
    },
  );

  test(
    'refresh retains reading position, tree and last good commit on failure',
    () async {
      await reader.openGitHub(url);
      await reader.openDocument('day 1.markdown');
      final revision = reader.revision;
      await reader.refreshGitHub();
      expect(reader.message, '已是最新提交');
      expect(reader.revision, revision);
      server.commit = '12345678abcd';
      server.files['docs/day 1.markdown'] = '1234';
      server.files['docs/extra.md'] = 'aa11';
      server.blobs['1234'] = utf8.encode('# Day One');
      reader.bridge = _Bridge();
      await reader.refreshGitHub();
      expect(reader.message, '已更新到最新提交 1234567');
      expect(reader.gitHubCommit, '1234567');
      expect(reader.title, 'Day One');
      expect(reader.tree, hasLength(3));
      expect(reader.progress, .42);
      expect(reader.history.current?.state?.blockIndex, 7);
      expect(reader.history.canGoBack, isTrue);
      server.commit = '7654321aaa';
      server.files['docs/day 1.markdown'] = '5555';
      server.blobError = 503;
      await reader.refreshGitHub();
      expect(reader.message, '刷新失败，仍显示上次读取的内容');
      expect(reader.gitHubCommit, '1234567');
      expect(reader.title, 'Day One');
      server.offline = true;
      await reader.refreshGitHub();
      expect(reader.message, '刷新失败，仍显示上次读取的内容');
      expect(reader.content, '# Day One');
    },
  );

  test(
    'an absent path in a readable tree never prompts for credentials',
    () async {
      for (final truncated in [false, true]) {
        server.truncated = truncated;
        for (final path in ['blob/main/missing.md', 'tree/main/missing']) {
          await reader.openGitHub('github.com/org/book/$path');
          expect(reader.message, truncated ? '仓库文件过多，目录可能不完整' : '仓库中找不到该文件');
          expect(reader.messageAction, isNull);
          expect(reader.atHome, isTrue);
        }
      }
      server.truncated = false;
      await reader.openGitHub(url);
      await reader.openDocument('gone.md');
      expect(reader.message, '仓库中找不到该文件');
      expect(reader.messageAction, isNull);
      await reader.openLink('missing.md');
      expect(reader.message, '仓库中找不到该文件');
      expect(reader.messageAction, isNull);
      server.blobError = 404;
      await reader.openGitHub('github.com/org/book/blob/main/README.md');
      expect(reader.message, '仓库中找不到该文件');
      expect(reader.messageAction, isNull);
    },
  );

  test('empty and unreadable GitHub workspaces report open failures', () async {
    server.files.clear();
    expect(await reader.openGitHub('org/book'), isFalse);
    expect(reader.lastGitHubError, '「book」中没有 Markdown 文档');
    expect(reader.message, reader.lastGitHubError);

    server.files['README.md'] = 'aa11';
    server.blobs['aa11'] = [0xff];
    expect(await reader.openGitHub('org/book'), isFalse);
    expect(reader.lastGitHubError, '文件不是可读的 UTF-8 文本，无法打开。');
    expect(reader.message, reader.lastGitHubError);
    expect(reader.hasPendingGitHubRetry, isFalse);
  });

  test('URL, network, truncation and rate-limit messages', () async {
    await reader.openGitHub('gitlab.com/org/book');
    expect(reader.message, '无法识别的 GitHub 地址，请粘贴仓库、目录或 .md 文件链接');
    expect(reader.lastGitHubError, reader.message);
    expect(server.requests, isEmpty);
    server.offline = true;
    await reader.openGitHub('org/book');
    expect(reader.message, '无法连接 GitHub，请检查网络');
    server.offline = false;
    server.truncated = true;
    await reader.openGitHub(url);
    expect(reader.message, '仓库文件过多，目录可能不完整');
    expect(reader.lastGitHubError, isNull);
    server.error = 429;
    await reader.openGitHub('org/book');
    expect(reader.message, 'GitHub 请求过于频繁，请稍后再试，或填写 Token 提高额度');
    expect(reader.hasPendingGitHubRetry, isTrue);
    expect(reader.actionLabel, '填写 Token');
    expect(await reader.setGitHubToken('good'), isTrue);
    expect(reader.message, 'GitHub 请求过于频繁，请稍后再试');
    expect(reader.lastGitHubError, reader.message);
    expect(reader.hasPendingGitHubRetry, isFalse);
    expect(reader.actionLabel, isNull);
    expect(reader.title, 'Introduction');
  });

  test(
    'titles load after the initial document with bounded parallelism and a cap',
    () async {
      server.files.clear();
      for (var i = 0; i < 310; i++) {
        server.files['page$i.md'] = 'blob$i';
        server.blobs['blob$i'] = utf8.encode('# Title $i');
      }
      server.files['README.md'] = 'aa11';
      final requested = <String>[];
      int active = 0, peak = 0;
      server.intercept = (request) async {
        if (request.url.host != 'raw.githubusercontent.com') return null;
        final name = request.url.pathSegments.last;
        requested.add(name);
        active++;
        if (active > peak) peak = active;
        await Future<void>.delayed(Duration.zero);
        active--;
        return name == 'page1.md' ? http.Response('', 503) : null;
      };

      await reader.openGitHub('org/book');
      expect(reader.title, 'Repository');
      expect(requested.first, 'README.md');
      expect(requested.length, lessThanOrEqualTo(301));
      expect(peak, inInclusiveRange(2, 8));
      expect(reader.tree, hasLength(311));
      String title(int i) => reader.tree
          .singleWhere((node) => node.relPath == 'page$i.md')
          .displayTitle;
      expect(title(1), 'page1.md');
      expect(title(2), 'Title 2');
      expect(title(309), 'page309.md');
      await reader.openDocument('page309.md');
      expect(title(309), 'Title 309');
    },
  );

  test(
    'failed initial reads preserve the last offline tree and URL alias',
    () async {
      final cache = await diskCache();
      final local = controller(cache: cache);
      await local.openGitHub('org/book');
      final recent = local.recent.single;
      await local.home();

      server.commit = 'changed';
      server.files['README.md'] = 'bad';
      server.blobError = 503;
      await local.openWorkspace(recent);
      expect(local.atHome, isTrue);
      server.intercept = (request) async =>
          request.url.path == '/repos/org/book'
          ? jsonResponse({'default_branch': 'other'})
          : null;
      await local.openGitHub('org/book');
      expect(local.atHome, isTrue);
      server.intercept = null;
      server.offline = true;
      await local.openGitHub('org/book');
      expect(local.gitHub?.ref, 'main');
      expect(local.gitHubCommit, 'abc1234');
      expect(local.relPath, 'README.md');
      expect(local.content, '# Repository');
    },
  );

  test('offline URL open skips evicted blobs during the title scan', () async {
    final root = await Directory.systemTemp.createTemp('offline-github');
    addTearDown(() => root.delete(recursive: true));
    final local = controller(cache: GitHubCache(directory: root));
    await local.openGitHub('org/book');
    await local.home();
    await File('${root.path}/github-cache/aa11').delete();
    server.offline = true;
    server.requests.clear();
    await local.openGitHub('org/book');
    expect(local.isGitHub, isTrue);
    expect(local.relPath, 'docs/day 1.markdown');
    expect(server.requests, hasLength(1));
    await local.openDocument('README.md');
    expect(local.message, '无法连接 GitHub，请检查网络');
    expect(local.title, 'Day 1');
  });

  test(
    'GitHub node copy handles clipboard failures and late launch failures are discarded after switching workspaces',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          throw PlatformException(code: 'clipboard_error');
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final launchCompleter = Completer<bool>();
      final local = ReaderController(
        store,
        httpClient: server.client,
        tokenStore: tokens,
        gitHubCache: GitHubCache.disabled(),
        launchExternalUrl: (_) => launchCompleter.future,
      );
      addTearDown(local.dispose);

      await local.openGitHub('org/book');
      final node = local.tree.first;
      expect(await local.copyNodeGitHubUrl(node), isFalse);
      expect(local.message, '复制失败，请重试');

      local.dismissStatus();
      final openFuture = local.openNodeOnGitHub(node);
      await local.home();
      launchCompleter.complete(false);
      expect(await openFuture, isFalse);
      expect(local.message, isNull);
    },
  );
}
