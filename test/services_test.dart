import 'dart:convert';
import 'dart:io';

import 'package:eggplant_markdown/domain/models.dart';
import 'package:eggplant_markdown/services/local_asset_server.dart';
import 'package:eggplant_markdown/services/workspace_fs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _LoopbackHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late Directory root;
  late IoWorkspaceFs fs;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('eggplant_reader_');
    root = await Directory('${temp.path}/book').create();
    for (final file in [
      'README.md',
      '09 章/README.md',
      '09 章/image #1.png',
      '09 章/starter/main.blood',
      '.git/a.md',
      'build/a.md',
      'node_modules/a.md',
    ]) {
      await (await File('${root.path}/$file').create(recursive: true))
          .writeAsString('# $file');
    }
    fs = IoWorkspaceFs(await IoWorkspaceFs.fromPath(root.path));
  });
  tearDown(() async => temp.delete(recursive: true));

  test(
    'read-only IO excludes hidden branches and rejects escapes and symlinks',
    () async {
      final outside = await Directory('${temp.path}/external').create();
      final external = await File('${outside.path}/outside.png')
          .writeAsString('private');
      if (Platform.isWindows) {
        // Directory junctions also cross the workspace boundary and can be
        // created on Windows machines without Developer Mode.
        final junction = await Process.run(
          'cmd.exe',
          ['/d', '/c', 'mklink', '/J', r'book\alias', 'external'],
          workingDirectory: temp.path,
        );
        expect(junction.exitCode, 0, reason: junction.stderr.toString());
        expect(await File('${root.path}/alias/outside.png').exists(), isTrue);
        expect(await fs.exists('alias/outside.png'), isFalse);
      } else {
        await Link('${root.path}/alias.png').create(external.path);
        expect(await fs.exists('alias.png'), isFalse);
      }
      expect(
        await fs.listMarkdownEntries(),
        unorderedEquals(['README.md', '09 章/README.md']),
      );
      expect(
        await fs.readTextFile('09 章/starter/main.blood'),
        '# 09 章/starter/main.blood',
      );
      expect(await fs.exists('09 章'), isFalse);
      expect(await fs.exists('../external/outside.png'), isFalse);
      expect(await fs.getLastModified('README.md'), greaterThan(0));
      final single = IoWorkspaceFs(
        await IoWorkspaceFs.fromPath('${root.path}/README.md'),
      );
      expect(await single.listMarkdownEntries(), ['README.md']);
      expect(await single.exists('09 章/README.md'), isFalse);
    },
  );

  test('only the current session can read workspace images', () async {
    final server = LocalAssetServer(() => fs);
    await server.start();
    addTearDown(server.close);
    final client = _LoopbackHttp().createHttpClient(null)
      ..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));

    Future<int> status(Uri url) async {
      final response = await (await client.getUrl(url)).close();
      await response.drain<void>();
      return response.statusCode;
    }

    const image = '09 章/image #1.png';
    Uri mediaUrl() => server
        .mediaBase('README.md')
        .resolveUri(Uri(pathSegments: image.split('/')));
    final original = mediaUrl();
    expect(await status(original), HttpStatus.ok);
    for (final prefix in ['local', 'local/invalid']) {
      final url = server.origin.replace(
        pathSegments: [...prefix.split('/'), ...image.split('/')],
      );
      expect(
        await status(url),
        anyOf(HttpStatus.forbidden, HttpStatus.notFound),
      );
    }

    await server.close();
    await server.start();
    expect(
      await status(original.replace(port: server.origin.port)),
      anyOf(HttpStatus.forbidden, HttpStatus.notFound),
    );
    expect(await status(mediaUrl()), HttpStatus.ok);
  });

  test('loopback serves real offline assets and relative media, never text or arbitrary files', () async {
    final server = LocalAssetServer(() => fs);
    await server.start();
    addTearDown(server.close);
    final client = _LoopbackHttp().createHttpClient(null)
      ..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    Future<(int, String?, String)> get(Uri uri) async {
      final response = await (await client.getUrl(uri)).close();
      return (
        response.statusCode,
        response.headers.contentType?.mimeType,
        await utf8.decodeStream(response),
      );
    }

    expect(server.origin.host, '127.0.0.1');
    expect((await get(server.readerUrl)).$3, contains('EggplantBridge'));
    expect(
      (await get(server.origin.resolve('markdown-preview.css'))).$2,
      'text/css',
    );
    expect(
      (await get(server.origin.resolve('markdown-preview.js'))).$3,
      contains('MarkdownPreview'),
    );
    final base = server.mediaBase('09 章/README.md');
    expect(await get(base.resolve('image%20%231.png')), (
      200,
      'image/png',
      '# 09 章/image #1.png',
    ));
    expect((await get(base.resolve('README.md'))).$1, 404);
    expect((await get(base.resolve('missing.png'))).$1, 404);
    expect(
      (await get(server.mediaBase('README.md').resolve('..%2Foutside.png'))).$1,
      404,
    );
    for (final url in [server.readerUrl, base.resolve('image%20%231.png')]) {
      final (_, mime, body) = await get(url);
      final head = await (await client.headUrl(url)).close();
      expect(head.statusCode, HttpStatus.ok);
      expect(head.headers.contentType?.mimeType, mime);
      expect(head.contentLength, utf8.encode(body).length);
      expect(await head.isEmpty, isTrue);
    }
  });

  test(
    'SAF channel uses URI and relative paths without filesystem conversion',
    () async {
      const channel = MethodChannel('com.eggplant.markdown/storage');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const record = WorkspaceRecord(
        kind: WorkspaceKind.folder,
        location: 'content://sample/tree/abc',
        name: 'book',
      );
      final saf = WorkspaceFs.forRecord(record);
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.arguments['uri'], record.location);
        expect(call.arguments['folder'], isTrue);
        if (call.method != 'listMarkdownEntries') {
          expect(call.arguments['relPath'], 'README.md');
        }
        return switch (call.method) {
          'listMarkdownEntries' => ['README.md'],
          'readTextFile' => '# 文档',
          'readBytes' => Uint8List.fromList([1, 2, 3]),
          'exists' => true,
          'getLastModified' => 11,
          _ => fail('Unexpected method ${call.method}'),
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(await saf.listMarkdownEntries(), ['README.md']);
      expect(await saf.exists('README.md'), isTrue);
      expect(await saf.readTextFile('README.md'), '# 文档');
      expect(await saf.readBytes('README.md'), [1, 2, 3]);
      expect(await saf.getLastModified('README.md'), 11);
      await expectLater(
        saf.readBytes('../outside'),
        throwsA(isA<FileSystemException>()),
      );
    },
  );
}
