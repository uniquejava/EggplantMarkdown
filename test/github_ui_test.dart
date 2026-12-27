import 'package:eggplant_markdown/main.dart';
import 'package:eggplant_markdown/services/github_cache.dart';
import 'package:eggplant_markdown/services/persistence_store.dart';
import 'package:eggplant_markdown/state/reader_controller.dart';
import 'package:eggplant_markdown/ui/widgets/reader_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'github_fixture.dart';

Future<(ReaderController, FakeGitHub)> mountHome(
  WidgetTester tester,
  Size size, {
  bool private = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // The open form pre-fills from the clipboard; keep it empty and quiet.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? null : null,
  );
  SharedPreferences.setMockInitialValues({});
  final server = FakeGitHub()..private = private;
  final reader = ReaderController(
    await PersistenceStore.open(),
    httpClient: server.client,
    tokenStore: MemoryGitHubTokenStore(),
    gitHubCache: GitHubCache.disabled(),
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

void main() {
  for (final size in [const Size(390, 844), const Size(1240, 820)]) {
    testWidgets('$size opens a public repository from a pasted URL', (
      tester,
    ) async {
      final (reader, _) = await mountHome(tester, size);
      await tester.tap(find.text('从 GitHub 打开'));
      await tester.pumpAndSettle();
      expect(find.text('私有仓库需要访问令牌'), findsOneWidget);
      await tester.enterText(field(), 'https://github.com/org/book');
      await tester.pump();
      await tester.tap(find.widgetWithText(ShadButton, '打开'));
      await tester.pumpAndSettle();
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
    await tester.tap(find.text('从 GitHub 打开'));
    await tester.pumpAndSettle();
    expect(find.text('github.com/'), findsOneWidget);
    final input = tester.widget<EditableText>(field());
    expect(input.controller.text, 'org/');
    await tester.enterText(field(), 'org/book');
    await tester.pump();
    await tester.tap(find.widgetWithText(ShadButton, '打开'));
    await tester.pumpAndSettle();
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
    await tester.tap(find.text('从 GitHub 打开'));
    await tester.pumpAndSettle();
    await tester.enterText(field(), 'org/book');
    await tester.pump();
    await tester.tap(find.widgetWithText(ShadButton, '打开'));
    await tester.pumpAndSettle();
    expect(reader.message, '仓库不存在或需要授权访问');

    await tester.tap(find.text('填写 Token'));
    await tester.pumpAndSettle();
    expect(find.text('GitHub 访问令牌'), findsOneWidget);
    await tester.enterText(field(), 'good');
    await tester.pump();
    await tester.tap(find.widgetWithText(ShadButton, '保存'));
    await tester.pumpAndSettle();
    expect(find.text('GitHub 访问令牌'), findsNothing);
    expect(reader.hasGitHubToken, isTrue);
    expect(reader.isGitHub, isTrue);
    reader.dismissStatus();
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
}
