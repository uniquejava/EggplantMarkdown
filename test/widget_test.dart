import 'package:eggplant_markdown/domain/models.dart';
import 'package:eggplant_markdown/main.dart';
import 'package:eggplant_markdown/services/persistence_store.dart';
import 'package:eggplant_markdown/state/reader_controller.dart';
import 'package:eggplant_markdown/ui/screens/home_screen.dart';
import 'package:eggplant_markdown/ui/screens/reader_screen.dart';
import 'package:eggplant_markdown/ui/widgets/appearance_panel.dart';
import 'package:eggplant_markdown/ui/widgets/directory_panel.dart';
import 'package:eggplant_markdown/ui/widgets/find_bar.dart';
import 'package:eggplant_markdown/ui/widgets/outline_panel.dart';
import 'package:eggplant_markdown/ui/widgets/reader_controls.dart';
import 'package:eggplant_markdown/ui/widgets/source_viewer_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'workspace_fixture.dart';

Finder button(String label) => find.byWidgetPredicate(
  (widget) => widget is ReaderButton && widget.label == label,
);

Future<ReaderController> mount(
  WidgetTester tester,
  Size size, {
  bool home = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final store = await PersistenceStore.open();
  final workspace = MemoryWorkspace();
  final reader = ReaderController(
    store,
    openFs: (_) => workspace,
    picker: (_) async => workspace.record,
  );
  addTearDown(reader.dispose);
  await reader.openWorkspace(workspace.record);
  if (home) {
    await reader.home();
  } else {
    await reader.openDocument(chapter);
    reader.handleMessage({
      'type': 'headings',
      'headings': [
        const HeadingItem(id: '完整示例', text: '完整示例', level: 2).toJson(),
      ],
    });
  }
  await tester.pumpWidget(
    EggplantMarkdown(
      controller: reader,
      webViewBuilder: (_) => const Center(child: Text('WebView stub')),
    ),
  );
  await tester.pumpAndSettle();
  return reader;
}

void main() {
  for (final size in [
    const Size(390, 844),
    const Size(820, 900),
    const Size(1240, 820),
  ]) {
    testWidgets('Home $size can remove records and open a workspace', (
      tester,
    ) async {
      await mount(tester, size, home: true);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('EggplantMarkdown'), findsOneWidget);
      expect(find.text('打开单个文件'), findsOneWidget);
      expect(find.text('最近打开'), findsOneWidget);
      await tester.tap(button('移除 learn-blood'));
      await tester.pumpAndSettle();
      expect(find.text('最近打开'), findsNothing);
      await tester.tap(find.text('打开文件夹'));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsOneWidget);
    });
    testWidgets(
      'Reader $size directory, outline, appearance, find and source',
      (tester) async {
        final reader = await mount(tester, size);
        final wide = size.width >= 1024, phone = size.width < 600;
        expect(find.text('WebView stub'), findsOneWidget);
        expect(
          find.byType(DirectoryPanel),
          wide ? findsOneWidget : findsNothing,
        );
        expect(find.byType(OutlinePanel), wide ? findsOneWidget : findsNothing);
        if (!wide) {
          await tester.tap(button('目录'));
          await tester.pumpAndSettle();
        }
        expect(find.byType(DirectoryPanel), findsOneWidget);
        final filterFinder = find.descendant(
          of: find.byType(DirectoryPanel),
          matching: find.byType(ShadInput),
        );
        final beforeRect = tester.getRect(filterFinder);
        if (phone) expect(beforeRect.height, greaterThanOrEqualTo(48));
        await tester.enterText(find.byType(EditableText).first, 'nothing here');
        await tester.pumpAndSettle();
        expect(tester.getRect(filterFinder), beforeRect);
        expect(find.text('没有匹配的文档'), findsOneWidget);
        await tester.tap(button('清除筛选'));
        await tester.pumpAndSettle();
        if (!wide) {
          await tester.tapAt(Offset(size.width - 5, 200));
          await tester.pumpAndSettle();
          await tester.tap(button(phone ? '本文大纲' : '切换大纲'));
          await tester.pumpAndSettle();
        }
        expect(find.byType(OutlinePanel), findsOneWidget);
        await tester.tap(find.text('完整示例'));
        await tester.pumpAndSettle();
        expect(reader.activeHeading, '完整示例');
        await tester.tap(button('阅读外观'));
        await tester.pumpAndSettle();
        expect(find.byType(AppearancePanel), findsOneWidget);
        expect(find.text('舒适居中'), phone ? findsNothing : findsOneWidget);
        await tester.tap(find.text('A+'));
        await tester.pumpAndSettle();
        expect(reader.preferences.fontSize, phone ? 16 : 15);
        await tester.tap(find.text('浅色 · 纸墨'));
        await tester.pumpAndSettle();
        expect(reader.preferences.isDark, isFalse);
        await tester.tapAt(
          Offset(size.width * .45, phone ? 100 : size.height - 30),
        );
        await tester.pumpAndSettle();
        await tester.tap(button('文内查找'));
        await tester.pumpAndSettle();
        expect(find.byType(FindBar), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byType(FindBar),
            matching: find.byType(EditableText),
          ),
          'main',
        );
        reader.handleMessage({'type': 'findResult', 'current': 2, 'total': 9});
        await tester.pump();
        expect(find.text('2 / 9'), findsOneWidget);
        await tester.tap(button('关闭查找'));
        await tester.pumpAndSettle();
        await reader.openLink('starter/main.blood');
        await tester.pumpAndSettle();
        expect(find.byType(SourceViewerBar), findsOneWidget);
        expect(find.text('blood'), findsOneWidget);
        await tester.tap(button('返回文章'));
        await tester.pumpAndSettle();
        expect(reader.relPath, chapter);
      },
    );
  }

  testWidgets(
    'rotation retains the reading surface and respects phone touch targets',
    (tester) async {
      final reader = await mount(tester, const Size(390, 844));
      final surface = tester.element(find.text('WebView stub'));
      for (final label in ['目录', '后退', '阅读外观', '本文大纲', '文内查找']) {
        final size = tester.getSize(button(label));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      reader.handleMessage({
        'type': 'scroll',
        'direction': 'down',
        'y': 80,
        'progress': .25,
      });
      await tester.pumpAndSettle();
      expect(button('目录').hitTestable(), findsNothing);
      reader.handleMessage({'type': 'bodyTap'});
      await tester.pumpAndSettle();
      expect(button('目录').hitTestable(), findsOneWidget);
      for (final width in [599.0, 600.0, 1023.0, 1024.0, 1240.0, 390.0]) {
        tester.view.physicalSize = Size(width, 820);
        await tester.pumpAndSettle();
        expect(tester.element(find.text('WebView stub')), same(surface));
        expect(
          find.byType(DirectoryPanel),
          width >= 1024 ? findsOneWidget : findsNothing,
        );
        expect(reader.relPath, chapter);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('desktop shortcuts and focus restore independent panels', (
    tester,
  ) async {
    final reader = await mount(tester, const Size(1240, 820));
    Future<void> command(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
    }

    await command(LogicalKeyboardKey.backslash);
    expect(find.byType(DirectoryPanel), findsNothing);
    // Clicking the title bar on desktop must not toggle the right outline panel.
    await tester.tap(find.text('learn-blood'));
    await tester.pumpAndSettle();
    expect(find.byType(OutlinePanel), findsOneWidget);
    await tester.tap(button('专注模式'));
    await tester.pumpAndSettle();
    expect(find.byType(OutlinePanel), findsNothing);
    await tester.tap(button('退出专注'));
    await tester.pumpAndSettle();
    expect(find.byType(DirectoryPanel), findsNothing);
    expect(find.byType(OutlinePanel), findsOneWidget);
    await command(LogicalKeyboardKey.bracketLeft);
    expect(reader.relPath, 'README.md');
    await command(LogicalKeyboardKey.bracketRight);
    expect(reader.relPath, chapter);
    await command(LogicalKeyboardKey.minus);
    expect(reader.preferences.fontSize, 13);
    await command(LogicalKeyboardKey.digit0);
    expect(reader.preferences.fontSize, isNull);
    await command(LogicalKeyboardKey.keyF);
    expect(reader.find.isOpen, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(reader.find.isOpen, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
