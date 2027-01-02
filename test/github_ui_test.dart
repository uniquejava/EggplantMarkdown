import 'dart:async';

import 'package:eggplant_markdown/main.dart';
import 'package:eggplant_markdown/services/github_cache.dart';
import 'package:eggplant_markdown/services/github_errors.dart';
import 'package:eggplant_markdown/services/persistence_store.dart';
import 'package:eggplant_markdown/state/reader_controller.dart';
import 'package:eggplant_markdown/ui/widgets/directory_panel.dart';
import 'package:eggplant_markdown/ui/widgets/reader_controls.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'github_fixture.dart';

Future<(ReaderController, FakeGitHub)> mountHome(
  WidgetTester tester,
  Size size, {
  bool private = false,
  String? clipboard,
  Future<bool> Function(Uri url)? launchExternalUrl,
  ValueChanged<String?>? onClipboardSet,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.getData' && clipboard != null) {
        return {'text': clipboard};
      }
      if (call.method == 'Clipboard.setData') {
        onClipboardSet?.call((call.arguments as Map)['text'] as String?);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  SharedPreferences.setMockInitialValues({});
  final server = FakeGitHub()..private = private;
  final reader = ReaderController(
    await PersistenceStore.open(),
    httpClient: server.client,
    tokenStore: MemoryGitHubTokenStore(),
    gitHubCache: GitHubCache.disabled(),
    launchExternalUrl: launchExternalUrl,
  );
  addTearDown(reader.dispose);
  await tester.pumpWidget(
    EggplantMarkdown(
      controller: reader,
      webViewBuilder: (_) => const Center(child: Text('WebView stub')),
    ),
  );
  await tester.pumpAndSettle();
  return (reader, server);
}

Finder field() => find.byType(EditableText);

Future<void> showOpenForm(WidgetTester tester, [String? input]) async {
  await tester.tap(find.text('从 GitHub 打开'));
  await tester.pumpAndSettle();
  if (input != null) {
    await tester.enterText(field(), input);
    await tester.pump();
  }
}

Future<void> pressButton(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(ShadButton, label));
  await tester.pumpAndSettle();
}

Future<void> saveToken(WidgetTester tester, String action) async {
  await pressButton(tester, action);
  expect(find.text('GitHub 访问令牌'), findsOneWidget);
  await tester.enterText(field().last, 'good');
  await tester.pump();
  await pressButton(tester, '保存');
  expect(find.text('GitHub 访问令牌'), findsNothing);
}

void main() {
  testWidgets('a narrow GitHub file keeps the title tappable after a jump', (
    tester,
  ) async {
    final (reader, _) = await mountHome(tester, const Size(320, 680));
    expect(
      await reader.openGitHub('github.com/org/book/blob/main/README.md'),
      isTrue,
    );
    await reader.jump('chapter');
    await tester.pumpAndSettle();
    expect(reader.history.canGoBack, isTrue);
    expect(reader.workspace!.isFolder, isFalse);
    final title = find
        .ancestor(
          of: find.text(reader.title),
          matching: find.byType(GestureDetector),
        )
        .first;
    expect(tester.getSize(title).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('本文大纲'), findsOneWidget);
    await tester.tapAt(const Offset(12, 55));
    await tester.pumpAndSettle();
    Finder button(String label) => find.byWidgetPredicate(
      (widget) => widget is ReaderButton && widget.label == label,
    );
    await tester.tap(button('阅读设置'));
    await tester.pumpAndSettle();
    await tester.tap(button('关于'));
    await tester.pumpAndSettle();
    expect(find.text('关于 EggplantMarkdown'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final size in [const Size(390, 844), const Size(1240, 820)]) {
    testWidgets('$size opens a public repository from a pasted URL', (
      tester,
    ) async {
      final (reader, _) = await mountHome(tester, size);
      await showOpenForm(tester);
      expect(find.text('私有仓库需要访问令牌'), findsOneWidget);
      await tester.enterText(field(), 'https://github.com/org/book');
      await tester.pump();
      await pressButton(tester, '打开');
      expect(reader.isGitHub, isTrue);
      expect(reader.title, 'Repository');
      expect(find.text('WebView stub'), findsOneWidget);
      // The pasted host was trimmed into the fixed github.com/ prefix.
      expect(reader.gitHub?.display, 'github.com/org/book');
    });
  }

  testWidgets('prefills the most recent owner', (tester) async {
    final (reader, _) = await mountHome(tester, const Size(390, 844));
    await reader.openGitHub('org/book');
    await reader.home();
    await tester.pumpAndSettle();
    await showOpenForm(tester);
    expect(find.text('github.com/'), findsOneWidget);
    final input = tester.widget<EditableText>(field());
    expect(input.controller.text, 'org/');
    await tester.enterText(field(), 'org/book');
    await tester.pump();
    await pressButton(tester, '打开');
    expect(reader.isGitHub, isTrue);
  });

  testWidgets('private repository prompts for a token and retries', (
    tester,
  ) async {
    final (reader, _) = await mountHome(
      tester,
      const Size(390, 844),
      private: true,
    );
    await showOpenForm(tester, 'org/book');
    await pressButton(tester, '打开');
    expect(find.text('仓库不存在或需要授权访问'), findsOneWidget);
    expect(tester.widget<EditableText>(field()).controller.text, 'org/book');
    expect(reader.message, isNull);

    await saveToken(tester, '填写 Token');
    expect(find.text('从 GitHub 打开'), findsNothing);
    expect(reader.hasGitHubToken, isTrue);
    expect(reader.isGitHub, isTrue);
    expect(reader.lastGitHubDraft, isNull);
    reader.dismissStatus();
  });

  testWidgets('an anonymous fallback keeps the expired token warning', (
    tester,
  ) async {
    final (reader, server) = await mountHome(tester, const Size(390, 844));
    await reader.setGitHubToken('good');
    server.intercept = (request) async =>
        request.headers.containsKey('Authorization')
        ? http.Response('', 401)
        : null;
    await showOpenForm(tester, 'org/book');
    await pressButton(tester, '打开');
    expect(reader.isGitHub, isTrue);
    expect(find.text('从 GitHub 打开'), findsNothing);
    expect(find.text('GitHub Token 已失效，请重新填写'), findsOneWidget);
    expect(find.text('填写 Token'), findsOneWidget);
  });

  testWidgets('a cancelled request leaves the input ready to retry', (
    tester,
  ) async {
    final (reader, server) = await mountHome(tester, const Size(390, 844));
    server.intercept = (_) async => throw const GitHubRequestCancelled();
    await showOpenForm(tester, 'org/book');
    await pressButton(tester, '打开');
    expect(reader.message, isNull);
    expect(reader.lastGitHubError, isNull);
    expect(tester.widget<EditableText>(field()).controller.text, 'org/book');
    expect(find.text('无法连接 GitHub，请检查网络'), findsNothing);
    server.intercept = null;
    await pressButton(tester, '打开');
    expect(reader.isGitHub, isTrue);
  });

  testWidgets('network failure keeps the exact input for an in-place retry', (
    tester,
  ) async {
    final (reader, server) = await mountHome(tester, const Size(1240, 820));
    const input = 'org/book/tree/main/docs  ';
    await showOpenForm(tester, input);
    server.error = 500;
    await pressButton(tester, '打开');
    expect(find.text('无法连接 GitHub，请检查网络'), findsOneWidget);
    expect(tester.widget<EditableText>(field()).controller.text, input);
    expect(reader.message, isNull);

    server.error = null;
    await pressButton(tester, '打开');
    expect(reader.gitHub?.path, 'docs');
    expect(find.text('从 GitHub 打开'), findsNothing);
  });

  testWidgets('opening locks the form and blocks back until GitHub responds', (
    tester,
  ) async {
    final (reader, server) = await mountHome(tester, const Size(390, 844));
    await reader.openGitHub('org/book');
    await reader.home();
    await tester.pumpAndSettle();
    await showOpenForm(tester, 'org/book');
    final response = Completer<void>();
    server.intercept = (_) async {
      await response.future;
      return null;
    };
    await tester.tap(find.widgetWithText(ShadButton, '打开'));
    await tester.pump();
    expect(tester.widget<ShadInput>(find.byType(ShadInput)).enabled, isFalse);
    for (final label in ['org/', '设置', '取消', '打开中…']) {
      final button = find.widgetWithText(ShadButton, label);
      expect(tester.widget<ShadButton>(button).enabled, isFalse);
    }
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('打开中…'), findsOneWidget);
    response.complete();
    await tester.pumpAndSettle();
    expect(reader.isGitHub, isTrue);
    expect(find.text('打开中…'), findsNothing);
  });

  testWidgets('dismissing a failed open keeps the draft until success', (
    tester,
  ) async {
    final (reader, server) = await mountHome(tester, const Size(390, 844));
    await reader.openGitHub('org/book');
    await reader.home();
    await tester.pumpAndSettle();
    server.private = true;
    await showOpenForm(tester, 'org/book/tree/main/docs ');
    await pressButton(tester, '打开');
    await pressButton(tester, '取消');
    expect(reader.lastGitHubDraft, 'org/book/tree/main/docs');
    expect(reader.hasPendingGitHubRetry, isFalse);

    await showOpenForm(tester);
    expect(
      tester.widget<EditableText>(field()).controller.text,
      reader.lastGitHubDraft,
    );
    server.private = false;
    await pressButton(tester, '打开');
    expect(reader.gitHub?.path, 'docs');
    expect(reader.lastGitHubDraft, isNull);
  });

  testWidgets('a clipboard GitHub URL takes precedence over a draft', (
    tester,
  ) async {
    final (reader, _) = await mountHome(
      tester,
      const Size(390, 844),
      clipboard: 'https://github.com/org/book',
    );
    reader.saveGitHubDraft('old/repo');
    await showOpenForm(tester);
    expect(tester.widget<EditableText>(field()).controller.text, 'org/book');
  });

  testWidgets('editing after an auth error cancels the old token retry', (
    tester,
  ) async {
    final (reader, _) = await mountHome(
      tester,
      const Size(390, 844),
      private: true,
    );
    await showOpenForm(tester, 'org/book');
    await pressButton(tester, '打开');
    expect(reader.hasPendingGitHubRetry, isTrue);
    await tester.enterText(field(), 'other/repo');
    await tester.pump();
    expect(find.text('仓库不存在或需要授权访问'), findsNothing);
    expect(reader.hasPendingGitHubRetry, isFalse);

    await saveToken(tester, '设置');
    expect(reader.hasGitHubToken, isTrue);
    expect(reader.atHome, isTrue);
    expect(tester.widget<EditableText>(field()).controller.text, 'other/repo');
    reader.dismissStatus();
  });

  testWidgets('a saved token can still fail to open the repository', (
    tester,
  ) async {
    final (reader, server) = await mountHome(
      tester,
      const Size(390, 844),
      private: true,
    );
    await showOpenForm(tester, 'org/book');
    await pressButton(tester, '打开');
    expect(find.text('仓库不存在或需要授权访问'), findsOneWidget);
    await pressButton(tester, '打开');
    server.error = 404;
    await saveToken(tester, '填写 Token');
    expect(reader.hasGitHubToken, isTrue);
    expect(reader.atHome, isTrue);
    expect(reader.message, isNull);
    expect(find.text('找不到该仓库、分支或文件，或 Token 未授权访问此仓库'), findsOneWidget);
    expect(tester.widget<EditableText>(field()).controller.text, 'org/book');
    expect(reader.hasPendingGitHubRetry, isTrue);

    server.error = 500;
    await saveToken(tester, '填写 Token');
    expect(find.text('无法连接 GitHub，请检查网络'), findsOneWidget);
    expect(find.text('管理'), findsOneWidget);
    expect(reader.hasPendingGitHubRetry, isFalse);
    expect(reader.message, isNull);
    expect(tester.widget<EditableText>(field()).controller.text, 'org/book');
  });

  testWidgets('dismissing the auto prompt cancels the pending retry', (
    tester,
  ) async {
    final (reader, _) = await mountHome(
      tester,
      const Size(390, 844),
      private: true,
    );
    await reader.openGitHub('org/book');
    await tester.pumpAndSettle();
    await tester.tap(find.text('填写 Token'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ShadButton, '取消'));
    await tester.pumpAndSettle();
    expect(await reader.setGitHubToken('good'), isTrue);
    await tester.pumpAndSettle();
    expect(reader.atHome, isTrue);
    reader.dismissStatus();
  });

  testWidgets('repository panel lists branches and switches', (tester) async {
    final (reader, _) = await mountHome(tester, const Size(1240, 820));
    await reader.openGitHub('org/book');
    await tester.pumpAndSettle();
    await tester.tap(find.text('main').first);
    await tester.pumpAndSettle();
    expect(find.text('GitHub 仓库'), findsOneWidget);
    expect(find.text('org/book'), findsOneWidget);
    await tester.tap(find.text('other'));
    await tester.pumpAndSettle();
    expect(reader.gitHub?.ref, 'other');
    expect(
      find.byWidgetPredicate((w) => w is ReaderButton && w.label == '切换工作区'),
      findsOneWidget,
    );
  });

  testWidgets(
    'GitHub directory right-click menu opens and copies GitHub URLs without Finder',
    (tester) async {
      final launched = <Uri>[];
      String? copied;
      final (reader, _) = await mountHome(
        tester,
        const Size(1240, 820),
        launchExternalUrl: (uri) async {
          launched.add(uri);
          return true;
        },
        onClipboardSet: (value) => copied = value,
      );
      await reader.openGitHub('org/book');
      await tester.pumpAndSettle();

      Future<void> rightClick(Finder target) async {
        final gesture = await tester.startGesture(
          tester.getCenter(target),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.up();
        await tester.pumpAndSettle();
      }

      final folderItem = find.descendant(
        of: find.byType(DirectoryPanel),
        matching: find.text('docs'),
      );
      await rightClick(folderItem);
      expect(find.text('在 GitHub 中打开'), findsOneWidget);
      expect(find.text('复制 GitHub 链接'), findsOneWidget);
      expect(find.text('复制相对路径'), findsOneWidget);
      expect(find.text('在访达中显示'), findsNothing);
      expect(find.text('在文件资源管理器中显示'), findsNothing);
      expect(find.text('复制路径'), findsNothing);
      expect(find.text('标记为已读'), findsNothing);

      await tester.tap(find.text('在 GitHub 中打开'));
      await tester.pumpAndSettle();
      expect(
        launched.single.toString(),
        'https://github.com/org/book/tree/main/docs',
      );

      final fileItem = find.descendant(
        of: find.byType(DirectoryPanel),
        matching: find.text('Day 1'),
      );
      await rightClick(fileItem);
      expect(find.text('标记为已读'), findsNothing);
      expect(find.text('取消已读'), findsNothing);
      expect(find.text('刷新'), findsOneWidget);
      await tester.tap(find.text('复制 GitHub 链接'));
      await tester.pumpAndSettle();
      expect(
        copied,
        'https://github.com/org/book/blob/main/docs/day%201.markdown',
      );
      expect(reader.message, '已复制 GitHub 链接');
      reader.dismissStatus();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
