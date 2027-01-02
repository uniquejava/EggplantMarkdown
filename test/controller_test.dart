import 'dart:async';
import 'dart:io';

import 'package:eggplant_markdown/domain/document_tree_builder.dart';
import 'package:eggplant_markdown/domain/models.dart';
import 'package:eggplant_markdown/services/persistence_store.dart';
import 'package:eggplant_markdown/services/workspace_fs.dart';
import 'package:eggplant_markdown/state/reader_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'workspace_fixture.dart';

class _PendingWorkspace extends MemoryWorkspace {
  final path = Completer<String?>();

  @override
  bool get supportsLocalPath => true;

  @override
  Future<String?> resolveLocalPath(String relPath) => path.future;
}

class _Bridge implements ReaderBridge {
  ReadingState? state;
  final commands = <String>[];
  @override
  Future<ReadingState?> capture() async => state;
  @override
  Future<bool> scrollToHeading(String id) async => id != 'missing';
  @override
  void find(String action, [String? query]) => commands.add(action);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PersistenceStore store;
  late MemoryWorkspace fs;
  late ReaderController reader;
  late _Bridge bridge;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await PersistenceStore.open();
    fs = MemoryWorkspace();
    bridge = _Bridge();
    reader = ReaderController(store, openFs: (_) => fs)..bridge = bridge;
  });
  tearDown(() => reader.dispose());

  group('local sidebar actions', () {
    late File file;
    late Directory directory;
    late DocumentNode folder, article;
    late ReaderController local;
    late Future<bool> Function(String) reveal;
    late List<String> revealed, copied;

    setUp(() async {
      final previous = debugDefaultTargetPlatformOverride;
      addTearDown(() => debugDefaultTargetPlatformOverride = previous);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final root = await Directory.systemTemp.createTemp('reader_menu_');
      addTearDown(() => root.delete(recursive: true));
      directory = await Directory(p.join(root.path, '第 1 章')).create();
      file = await File(p.join(directory.path, 'intro.md'))
          .writeAsString('# Intro');
      revealed = [];
      copied = [];
      reveal = (_) async => true;
      local = ReaderController(
        store,
        revealFile: (path) {
          revealed.add(path);
          return reveal(path);
        },
      );
      addTearDown(local.dispose);
      await local.openWorkspace(await IoWorkspaceFs.fromPath(root.path));
      folder = local.tree.single;
      article = folder.children.single;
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
    });

    for (final (platform, error) in [
      (TargetPlatform.macOS, '无法在访达中显示，文件可能已被移动或删除'),
      (TargetPlatform.windows, '无法在文件资源管理器中显示，文件可能已被移动或删除'),
    ]) {
      test(
        '$platform reveals files and directories by canonical path',
        () async {
          debugDefaultTargetPlatformOverride = platform;
          expect(local.canRevealInFileManager, isTrue);
          expect(local.canCopyLocalPath, isTrue);
          expect(await local.revealNodeInFileManager(article), isTrue);
          expect(await local.revealNodeInFileManager(folder), isTrue);
          expect(revealed, [
            await file.resolveSymbolicLinks(),
            await directory.resolveSymbolicLinks(),
          ]);
          expect(local.message, isNull);
        },
      );

      test('$platform reports native failures and missing files', () async {
        debugDefaultTargetPlatformOverride = platform;
        reveal = (_) async => false;
        expect(await local.revealNodeInFileManager(folder), isFalse);
        expect(local.message, error);
        for (final failure in [
          PlatformException(code: 'reveal'),
          MissingPluginException(),
        ]) {
          local.dismissStatus();
          reveal = (_) async => throw failure;
          expect(await local.revealNodeInFileManager(article), isFalse);
          expect(local.message, error);
        }
        local.dismissStatus();
        revealed.clear();
        await file.delete();
        expect(await local.revealNodeInFileManager(article), isFalse);
        expect(local.message, error);
        expect(revealed, isEmpty);
      });
    }

    test('Android can copy IO paths but cannot reveal them', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(local.canRevealInFileManager, isFalse);
      expect(local.canCopyLocalPath, isTrue);
      expect(await local.revealNodeInFileManager(article), isFalse);
      expect(revealed, isEmpty);
      expect(await local.copyNodeLocalPath(article), isTrue);
      expect(copied, [await file.resolveSymbolicLinks()]);
    });

    test('copy uses canonical paths or the original relative path', () async {
      expect(await local.copyNodeLocalPath(folder), isTrue);
      expect(local.message, '已复制路径');
      await local.copyNodeRelativePath(article);
      expect(local.message, '已复制相对路径');
      await file.delete();
      expect(await local.copyNodeLocalPath(article), isFalse);
      expect(local.message, '无法获取本地路径，文件可能已被移动或删除');
      expect(copied, [
        await directory.resolveSymbolicLinks(),
        '第 1 章/intro.md',
      ]);
    });

    test(
      'home disables actions even with a previously selected node',
      () async {
        expect(local.gitHubWebUrlFor(article), isNull);
        await local.home();
        expect(local.canCopyLocalPath, isFalse);
        expect(local.canRevealInFileManager, isFalse);
        expect(await local.revealNodeInFileManager(article), isFalse);
        expect(await local.copyNodeLocalPath(article), isFalse);
        await local.copyNodeRelativePath(article);
        expect(copied, isEmpty);
        expect(revealed, isEmpty);
        expect(local.message, isNull);
      },
    );

    test('a clipboard error reports copy failure', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        throw PlatformException(code: 'clipboard');
      });
      expect(await local.copyNodeLocalPath(article), isFalse);
      expect(local.message, '复制失败，请重试');
      expect(await local.copyNodeRelativePath(article), isFalse);
      expect(local.message, '复制失败，请重试');
    });

    test('a late reveal failure does not replace the next status', () async {
      final started = Completer<void>();
      final result = Completer<bool>();
      reveal = (_) {
        started.complete();
        return result.future;
      };
      final showing = local.revealNodeInFileManager(article);
      await started.future;
      await local.home();
      local.status('已返回主页');
      result.complete(false);
      expect(await showing, isFalse);
      expect(local.message, '已返回主页');
    });

    test('pending paths are discarded when the workspace closes', () async {
      final pending = _PendingWorkspace();
      final other = ReaderController(
        store,
        openFs: (_) => pending,
        revealFile: (path) async {
          revealed.add(path);
          return true;
        },
      );
      addTearDown(other.dispose);
      await other.openWorkspace(tutorial);
      final node = other.tree.first;
      final showing = other.revealNodeInFileManager(node);
      final copying = other.copyNodeLocalPath(node);
      await other.home();
      pending.path.complete('/old/README.md');
      expect(await showing, isFalse);
      expect(await copying, isFalse);
      expect(revealed, isEmpty);
      expect(copied, isEmpty);
      expect(other.message, isNull);
    });
  });

  test(
    'invalid UTF-8 keeps a filename in the index and only errors on open',
    () async {
      final root = await Directory.systemTemp.createTemp('reader_index_');
      addTearDown(() => root.delete(recursive: true));
      await File('${root.path}/README.md').writeAsString('# Start');
      await File('${root.path}/broken.md').writeAsBytes([0xff]);
      final local = ReaderController(store);
      addTearDown(local.dispose);

      await local.openWorkspace(await IoWorkspaceFs.fromPath(root.path));
      expect(local.relPath, 'README.md');
      expect(local.tree.map((node) => node.displayTitle), [
        'Start',
        'broken.md',
      ]);
      expect(local.message, isNull);

      await local.openDocument('broken.md');
      expect(local.message, contains('broken.md'));
      expect(local.content, '# Start');
      expect(local.history.length, 1);
    },
  );

  test(
    'a failed folder switch releases only the unused macOS bookmark',
    () async {
      final root = await Directory.systemTemp.createTemp('reader_scopes_');
      addTearDown(() => root.delete(recursive: true));
      final article = await File('${root.path}/start.md')
          .writeAsString('# Start');
      final empty = await Directory('${root.path}/empty').create();
      const channel = MethodChannel('com.eggplant.markdown/storage');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final active = <String>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        final path = call.arguments as String;
        switch (call.method) {
          case 'resolveBookmark':
            active.add(path);
            return path;
          case 'releaseBookmark':
            active.remove(path);
            return null;
          default:
            fail('Unexpected method ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final local = ReaderController(store);
      addTearDown(local.dispose);
      await local.openWorkspace(await IoWorkspaceFs.fromPath(article.path));
      await local.openWorkspace(await IoWorkspaceFs.fromPath(empty.path));
      expect(local.content, '# Start');
      expect(active, {article.path});
      await local.home();
      expect(active, isEmpty);
    },
    skip: !Platform.isMacOS,
  );

  test(
    'initial selection skips unreadable recent and default documents',
    () async {
      fs.files[chapter] = '\x00';
      fs.files['README.md'] = '\x00';
      fs.files['08-download/README.md'] = 'No heading';
      await reader.openWorkspace(tutorial.visited(chapter, '九', 3));

      expect(reader.relPath, '08-download/README.md');
      expect(reader.content, 'No heading');
      expect(reader.message, isNull);
      expect(reader.history.length, 1);
    },
  );

  test('back from source skips deleted chapter visits and restores the earlier page', () async {
    await reader.openWorkspace(tutorial);
    bridge.state = ReadingState(scrollRatio: .4);
    await reader.openDocument(chapter);
    await reader.jump('完整示例');
    await reader.openLink('starter/main.blood');
    expect(reader.isSource, isTrue);

    bridge.state = ReadingState(scrollRatio: .8);
    fs.files.remove(chapter);
    await reader.back();
    expect(reader.isSource, isFalse);
    expect(reader.relPath, 'README.md');
    expect(reader.progress, .4);
    await reader.forward();
    expect(reader.isSource, isTrue);
    expect(reader.progress, .8);
  });

  test(
    'back from source goes home when the only article was deleted',
    () async {
      await reader.openWorkspace(tutorial.visited(chapter, '九', 3));
      await reader.openLink('starter/main.blood');
      expect(reader.isSource, isTrue);
      fs.files.remove(chapter);

      await reader.back();
      expect(reader.atHome, isTrue);
      expect(reader.isSource, isFalse);
      expect(reader.history.current, isNull);
      expect(reader.busy, isFalse);
    },
  );

  test('a deleted forward target cannot strand the reader in source', () async {
    await reader.openWorkspace(tutorial);
    await reader.openLink('09-injection/starter/main.blood');
    await reader.openDocument(chapter);
    await reader.back();
    expect(reader.isSource, isTrue);

    fs.files.remove(chapter);
    await reader.forward();
    expect(reader.relPath, 'README.md');
    expect(reader.isSource, isFalse);
  });

  test(
    'saved preferences from before sidebar support keep both panels open',
    () {
      final previous = ReaderPreferences.fromJson({
        'isDark': false,
        'comfortWidth': false,
        'fontSize': 18,
      });
      expect(previous.showDirectory, isTrue);
      expect(previous.showOutline, isTrue);
      expect(previous.resumeOnStartup, isTrue);
      expect(previous.isDark, isFalse);
      expect(previous.fontSize, 18);
    },
  );

  test('preference defaults, bounds, and round trip', () async {
    expect(store.preferences.isDark, isTrue);
    expect(store.preferences.comfortWidth, isTrue);
    expect(store.preferences.fontSize, isNull);
    reader.setFontSize(35);
    expect(reader.preferences.fontSize, 22);
    reader.setFontSize(-8);
    expect(reader.preferences.fontSize, 12);
    await store.savePreferences(
      reader.preferences.copyWith(
        isDark: false,
        comfortWidth: false,
        showDirectory: false,
      ),
    );
    final saved = (await PersistenceStore.open()).preferences;
    expect(saved.toJson(), {
      'isDark': false,
      'comfortWidth': false,
      'showDirectory': false,
      'showOutline': true,
      'resumeOnStartup': true,
      'fontSize': 12,
    });
    reader.resetSize();
    expect(store.preferences.fontSize, isNull);
  });

  test(
    'starting at home preserves recents and respects explicit paths',
    () async {
      await reader.openWorkspace(fs.record);
      await reader.openDocument(chapter);
      reader.setPreferences(
        reader.preferences.copyWith(resumeOnStartup: false),
      );
      reader.setFontSize(18);
      final next = ReaderController(store, openFs: (_) => fs);
      addTearDown(next.dispose);
      await next.initialize(initialPath: '');
      expect(next.atHome, isTrue);
      expect(next.recent.single.lastDocument, chapter);
      await next.initialize(initialPath: Directory.current.path);
      expect(next.atHome, isFalse);
    },
  );

  test(
    'recent list is bounded, deduplicated, removable and progress is scoped',
    () async {
      for (var i = 0; i < 22; i++) {
        await store.remember(
          WorkspaceRecord(
            kind: WorkspaceKind.folder,
            location: '/$i',
            name: 'Book $i',
          ),
        );
      }
      expect(store.recent.length, 20);
      expect(store.recent.last.name, 'Book 2');
      final record = store.recent.last.visited(chapter, '九', 22);
      await store.remember(record);
      expect(store.recent.first.lastDocument, chapter);
      expect(store.recent.where((w) => w.location == '/2'), hasLength(1));
      final state = ReadingState(
        scrollRatio: .51,
        anchorHeadingId: '练习',
        blockIndex: 7,
        blockOffset: -21,
        openDetailsIndexes: [1],
      );
      await store.saveReadingState('/2', chapter, state);
      await store.saveReadingState(
        '/3',
        chapter,
        ReadingState(scrollRatio: .2),
      );
      expect(store.readingState('/2', chapter)?.toJson(), state.toJson());
      expect(store.readingState('/3', chapter)?.scrollRatio, .2);
      expect(store.readingState('/2', 'README.md'), isNull);
      await store.remove(record);
      expect(store.recent.length, 19);
    },
  );

  group('document completion', () {
    void scroll(
      double progress, {
      bool userScrolled = true,
      String direction = 'none',
      bool? movedDown,
      int? revision,
    }) {
      const maxScroll = 10000;
      final y = progress * maxScroll;
      reader.handleMessage({
        'type': 'scroll',
        'revision': ?revision,
        'y': y,
        'progress': progress,
        'direction': direction,
        'movedDown': ?movedDown,
        'atBottom': maxScroll - y <= 32,
        'userScrolled': userScrolled,
      });
    }

    test(
      'the store tolerates bad data, sorts paths and removes empty lists',
      () async {
        const location = '/books/test';
        const key = 'completed."/books/test"';
        final prefs = await SharedPreferences.getInstance();
        expect(store.completedDocuments(location), isEmpty);
        await prefs.setString(key, 'broken');
        expect(store.completedDocuments(location), isEmpty);
        await store.saveCompletedDocuments(location, {'z.md', 'a.md'});
        expect(prefs.getStringList(key), ['a.md', 'z.md']);
        await store.saveCompletedDocuments(location, {});
        expect(prefs.containsKey(key), isFalse);
      },
    );

    test('reaching the bottom notifies once and survives restart', () async {
      await reader.openWorkspace(tutorial);
      var notifications = 0;
      reader.addListener(() => notifications++);
      scroll(.5);
      expect(reader.progress, .5);
      expect(notifications, 0);
      expect(reader.completedDocuments, isEmpty);
      scroll(1, direction: 'down', movedDown: true);
      expect(reader.isCompleted('README.md'), isTrue);
      expect(notifications, 1);
      scroll(1, direction: 'down', movedDown: true);
      expect(notifications, 1);
      expect(() => reader.completedDocuments.clear(), throwsUnsupportedError);

      await reader.home();
      expect(reader.completedDocuments, isEmpty);
      SharedPreferences.resetStatic();
      final restarted = ReaderController(
        await PersistenceStore.open(),
        openFs: (_) => MemoryWorkspace(),
      );
      addTearDown(restarted.dispose);
      await restarted.openWorkspace(tutorial);
      expect(restarted.completedDocuments, {'README.md'});
    });

    test(
      'scrolling down to the bottom completes even from mid-page or after an anchor jump',
      () async {
        await store.saveReadingState(
          tutorial.location,
          'README.md',
          ReadingState(scrollRatio: .5),
        );
        await reader.openWorkspace(tutorial);
        scroll(1, direction: 'down', movedDown: true);
        expect(reader.completedDocuments, {'README.md'});

        await reader.openLink('09-injection/README.md#完整示例');
        expect(reader.targetAnchor, '完整示例');
        scroll(1, direction: 'down', movedDown: true);
        expect(reader.completedDocuments, {'README.md', chapter});
      },
    );

    test('only downward user movement at the bottom can complete a read', () async {
      await reader.openWorkspace(tutorial);
      scroll(1, userScrolled: false, movedDown: false);
      scroll(.9999, movedDown: false);
      expect(reader.completedDocuments, isEmpty);
      scroll(.999, direction: 'up');
      expect(reader.completedDocuments, isEmpty);
      scroll(1, direction: 'down', movedDown: true);
      expect(reader.completedDocuments, {'README.md'});
    });

    test('stale scrolls cannot update or complete the next page', () async {
      await reader.openWorkspace(tutorial);
      final previous = reader.revision;
      await reader.openDocument(chapter);
      scroll(1, revision: previous, direction: 'down', movedDown: true);
      expect(reader.progress, 0);
      expect(reader.barHidden, isFalse);
      expect(reader.completedDocuments, isEmpty);

      scroll(1, revision: reader.revision, direction: 'down', movedDown: true);
      expect(reader.completedDocuments, {chapter});
    });

    test(
      'unchecking while parked at the bottom stays unchecked until leaving the bottom',
      () async {
        await reader.openWorkspace(tutorial);
        final path = reader.relPath;
        scroll(1, direction: 'down', movedDown: true);
        expect(reader.isCompleted(path), isTrue);

        reader.toggleCompleted(path);
        expect(reader.isCompleted(path), isFalse);
        expect(store.completedDocuments(tutorial.location), isEmpty);

        // Staying in the bottom region does not immediately re-check.
        scroll(1, direction: 'down', movedDown: true);
        expect(reader.isCompleted(path), isFalse);

        // Leaving the bottom and scrolling back down re-enables completion.
        scroll(.7, direction: 'up', movedDown: false);
        scroll(1, direction: 'down', movedDown: true);
        expect(reader.isCompleted(path), isTrue);
      },
    );

    test(
      'unchecking away from the bottom still allows scrolling down to complete',
      () async {
        await reader.openWorkspace(tutorial);
        final path = reader.relPath;
        reader.toggleCompleted(path);
        scroll(.5, direction: 'down', movedDown: true);
        reader.toggleCompleted(path);
        expect(reader.isCompleted(path), isFalse);
        scroll(1, direction: 'down', movedDown: true);
        expect(reader.isCompleted(path), isTrue);
      },
    );

    test('scrolling through source code never completes it', () async {
      await reader.openWorkspace(tutorial);
      await reader.openLink('09-injection/starter/main.blood');
      expect(reader.isSource, isTrue);
      scroll(1, direction: 'down', movedDown: true);
      expect(reader.progress, 1);
      expect(reader.completedDocuments, isEmpty);
      expect(store.completedDocuments(tutorial.location), isEmpty);
    });

    test(
      'identical paths are independent across workspace locations',
      () async {
        final reader = ReaderController(store, openFs: MemoryWorkspace.new);
        addTearDown(reader.dispose);
        await reader.openWorkspace(tutorial);
        reader.toggleCompleted('README.md');
        await reader.openWorkspace(single);
        expect(reader.relPath, 'README.md');
        expect(reader.completedDocuments, isEmpty);
        await reader.home();
        reader.toggleCompleted(chapter);
        expect(reader.completedDocuments, isEmpty);
        await reader.openWorkspace(tutorial);
        expect(reader.completedDocuments, {'README.md'});
      },
    );
  });

  test('chapter journey restores per-visit state, source progress, anchors and restart', () async {
    await reader.openWorkspace(tutorial);
    expect(reader.relPath, 'README.md');
    bridge.state = ReadingState(blockIndex: 5, scrollRatio: .8);
    await reader.openLink('09-injection/');
    bridge.state = ReadingState(blockIndex: 4, scrollRatio: .18);
    await reader.jump('完整示例');
    expect(reader.history.length, 3);
    bridge.state = ReadingState(
      blockIndex: 30,
      openDetailsIndexes: [0],
      scrollRatio: .65,
    );
    await reader.openLink('starter/main.blood');
    expect(reader.isSource, isTrue);
    expect(store.recent.single.lastDocument, chapter);
    bridge.state = ReadingState(scrollRatio: .31);
    await reader.back();
    expect(reader.history.current!.state!.openDetailsIndexes, [0]);
    expect(reader.progress, .65);
    bridge.state = null;
    await reader.forward();
    expect(reader.progress, .31);
    await reader.back();
    await reader.openLink('#动手练习');
    expect(reader.history.canGoForward, isFalse);
    bridge.state = ReadingState(
      scrollRatio: .83,
      blockIndex: 41,
      openDetailsIndexes: [0],
    );
    await reader.openLink('../08-download/');
    expect(reader.title, '08 · 下载');
    bridge.state = null;
    await reader.back();
    expect(reader.relPath, chapter);
    expect(reader.progress, .83);
    await reader.openLink('../README.md#章节目录');
    expect(reader.targetAnchor, '章节目录');
    expect(reader.progress, 0);
    expect(reader.history.current!.state!.scrollRatio, .8);
    await reader.back();
    await reader.home();
    await reader.initialize();
    expect(reader.relPath, chapter);
    expect(reader.progress, .83);
    expect(reader.history.current!.state!.openDetailsIndexes, [0]);
  });

  test(
    'single-file scope upgrade locates the right README and resumes the link',
    () async {
      final singleFs = MemoryWorkspace(single)..files['README.md'] = article;
      final other = ReaderController(
        store,
        openFs: (record) => record.isFolder ? fs : singleFs,
        picker: (_) async => tutorial,
      );
      addTearDown(other.dispose);
      await other.openWorkspace(single);
      expect(other.tree.length, 1);
      await other.openLink('../08-download/');
      expect(other.message, contains('教程根目录'));
      expect(other.history.length, 1);
      await other.pick(WorkspaceKind.folder, continueLink: '../08-download/');
      expect(other.relPath, '08-download/README.md');
      await other.back();
      expect(other.relPath, chapter);
      expect(store.recent.length, 2);
    },
  );

  test(
    'a folder upgrade distinguishes identical chapters by native path',
    () async {
      final root = await Directory.systemTemp.createTemp('reader_chapters_');
      addTearDown(() => root.delete(recursive: true));
      for (final folder in ['a', 'b']) {
        final file = File(p.join(root.path, folder, 'README.md'));
        await file.create(recursive: true);
        await file.writeAsString('# Same chapter');
      }
      await File(p.join(root.path, 'a', 'next.md')).writeAsString('# Next');
      final local = ReaderController(store);
      addTearDown(local.dispose);
      await local.openWorkspace(
        await IoWorkspaceFs.fromPath(p.join(root.path, 'a', 'README.md')),
      );
      await local.openWorkspace(
        await IoWorkspaceFs.fromPath(root.path),
        continueLink: 'next.md',
      );
      expect(local.relPath, 'a/next.md');
      await local.back();
      expect(local.relPath, 'a/README.md');
    },
  );

  test(
    'scroll, find lock, tap and invalid links leave the visit count alone',
    () async {
      await reader.openWorkspace(tutorial);
      void scroll(int y, String direction) => reader.handleMessage({
        'type': 'scroll',
        'y': y,
        'direction': direction,
        'progress': .41,
      });
      scroll(72, 'down');
      expect(reader.barHidden, isFalse);
      scroll(73, 'down');
      expect(reader.barHidden, isTrue);
      reader.handleMessage({'type': 'bodyTap'});
      expect(reader.barHidden, isFalse);
      scroll(100, 'down');
      scroll(90, 'up');
      expect(reader.barHidden, isFalse);
      reader.openFind();
      scroll(125, 'down');
      expect(reader.barHidden, isFalse);
      reader.search('main');
      reader.nextMatch();
      reader.nextMatch(previous: true);
      reader.closeFind();
      expect(bridge.commands, [
        'findInPage',
        'findNext',
        'findPrev',
        'clearFind',
      ]);
      await reader.openLink('#missing');
      expect(reader.message, contains('标题'));
      await reader.openLink('missing.md');
      expect(reader.message, contains('missing.md'));
      expect(reader.history.length, 1);
    },
  );

  test('resume reload keeps the paragraph and retains rendered content on file loss', () async {
    await reader.openWorkspace(tutorial);
    final initial = reader.revision;
    await reader.checkCurrentFileUpdated();
    expect(reader.revision, initial);
    bridge.state = ReadingState(blockIndex: 4, scrollRatio: .21);
    fs.modified++;
    fs.files['README.md'] = '# 新标题';
    await reader.checkCurrentFileUpdated();
    expect(reader.title, '新标题');
    expect(reader.history.current!.state!.blockIndex, 4);
    expect(reader.tree.first.displayTitle, '新标题');
    fs.modified++;
    fs.files.remove('README.md');
    await reader.checkCurrentFileUpdated();
    expect(reader.content, '# 新标题');
    expect(reader.actionLabel, '重新选择');
    expect(reader.history.length, 1);
  });

  test('empty folder is actionable and first natural chapter is used without index', () async {
    fs.files.remove('README.md');
    await reader.openWorkspace(tutorial);
    expect(reader.relPath, '08-download/README.md');
    await reader.home();
    fs.files.clear();
    await reader.openWorkspace(tutorial);
    expect(reader.atHome, isTrue);
    expect(reader.actionLabel, '换个文件夹');
  });

  test('clipboard errors in copyNodeRelativePath report failure cleanly', () async {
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

    await reader.openWorkspace(tutorial);
    final node = reader.tree.first;
    expect(await reader.copyNodeRelativePath(node), isFalse);
    expect(reader.message, '复制失败，请重试');
  });

  test('refreshWorkspace discovers added local files and reloads current content', () async {
    await reader.openWorkspace(tutorial);
    reader.filter('download');
    bridge.state = ReadingState(blockIndex: 3, scrollRatio: .35);
    final before = reader.revision;

    fs.files['08-download/new-note.md'] = '# 新增笔记';
    fs.files['README.md'] = '# 更新后的首页\n\n新内容';
    fs.modified++;

    await reader.refreshWorkspace();

    expect(reader.revision, greaterThan(before));
    expect(reader.relPath, 'README.md');
    expect(reader.title, '更新后的首页');
    expect(reader.content, '# 更新后的首页\n\n新内容');
    expect(reader.query, 'download');
    expect(reader.history.current!.state!.blockIndex, 3);
    expect(
      documents(reader.tree).map((node) => node.relPath),
      contains('08-download/new-note.md'),
    );
    expect(reader.message, '已刷新目录和文档');
  });

  test('refreshWorkspace falls back cleanly when current local file is removed', () async {
    await reader.openWorkspace(tutorial);
    fs.files.remove('README.md');

    await reader.refreshWorkspace();

    expect(reader.relPath, '08-download/README.md');
    expect(reader.message, '已刷新目录和文档');
  });

  test('refreshWorkspace reloads a single local file', () async {
    final single = const WorkspaceRecord(
      kind: WorkspaceKind.file,
      location: '/books/note.md',
      name: 'note.md',
    );
    final singleFs = MemoryWorkspace(single)
      ..files.clear()
      ..files['note.md'] = '# 初版';
    final local = ReaderController(
      await PersistenceStore.open(),
      openFs: (_) => singleFs,
    );
    addTearDown(local.dispose);

    await local.openWorkspace(single);
    expect(local.title, '初版');

    singleFs.files['note.md'] = '# 修订版';
    singleFs.modified++;
    await local.refreshWorkspace();

    expect(local.title, '修订版');
    expect(local.content, '# 修订版');
    expect(local.message, '已刷新文档');
  });

  test('refreshWorkspace preserves readable unindexed markdown document and history', () async {
    fs.files['.github/CONTRIBUTING.md'] = '# 贡献指南';
    await reader.openWorkspace(tutorial);
    await reader.openLink('.github/CONTRIBUTING.md');
    expect(reader.relPath, '.github/CONTRIBUTING.md');
    expect(reader.history.canGoBack, isTrue);

    fs.files['.github/CONTRIBUTING.md'] = '# 贡献指南（已更新）';
    fs.files['08-download/extra.md'] = '# 补充文档';
    await reader.refreshWorkspace();

    expect(reader.relPath, '.github/CONTRIBUTING.md');
    expect(reader.title, '贡献指南（已更新）');
    expect(reader.content, '# 贡献指南（已更新）');
    expect(reader.history.canGoBack, isTrue);
    expect(
      documents(reader.tree).map((node) => node.relPath),
      contains('08-download/extra.md'),
    );
  });

  test('WebView refresh message triggers workspace refresh', () async {
    await reader.openWorkspace(tutorial);
    fs.files['08-download/from-webview.md'] = '# 来自 WebView 快捷键';
    fs.files['README.md'] = '# 快捷键刷新后';

    reader.handleMessage({'type': 'refresh', 'revision': reader.revision});
    await Future<void>.delayed(Duration.zero);

    expect(reader.title, '快捷键刷新后');
    expect(
      documents(reader.tree).map((node) => node.relPath),
      contains('08-download/from-webview.md'),
    );
  });
}
