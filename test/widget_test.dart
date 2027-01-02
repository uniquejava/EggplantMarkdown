import 'package:eggplant_markdown/domain/models.dart';
import 'package:eggplant_markdown/main.dart';
import 'package:eggplant_markdown/services/persistence_store.dart';
import 'package:eggplant_markdown/services/window_chrome.dart';
import 'package:eggplant_markdown/state/reader_controller.dart';
import 'package:eggplant_markdown/ui/screens/home_screen.dart';
import 'package:eggplant_markdown/ui/screens/reader_screen.dart';
import 'package:eggplant_markdown/ui/theme/reader_theme.dart';
import 'package:eggplant_markdown/ui/widgets/appearance_panel.dart';
import 'package:eggplant_markdown/ui/widgets/directory_panel.dart';
import 'package:eggplant_markdown/ui/widgets/find_bar.dart';
import 'package:eggplant_markdown/ui/widgets/outline_panel.dart';
import 'package:eggplant_markdown/ui/widgets/reader_controls.dart';
import 'package:eggplant_markdown/ui/widgets/source_viewer_bar.dart';
import 'package:eggplant_markdown/ui/widgets/windows_title_bar.dart';
import 'package:flutter/gestures.dart';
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
  bool resetPreferences = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (resetPreferences) SharedPreferences.setMockInitialValues({});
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

void expectSidebarSizes(
  WidgetTester tester, {
  required double directory,
  required double outline,
}) {
  final chapterTitle = find.descendant(
    of: find.byType(DirectoryPanel),
    matching: find.text('给同一本书换运费'),
  );
  final heading = find.descendant(
    of: find.byType(OutlinePanel),
    matching: find.text('完整示例'),
  );
  expect(tester.widget<Text>(chapterTitle).style!.fontSize, directory);
  expect(tester.widget<Text>(heading).style!.fontSize, outline);
}

void main() {
  for (final size in [
    const Size(390, 844),
    const Size(820, 900),
    const Size(1240, 820),
  ]) {
    testWidgets(
      'Settings and About $size open independently from home and the reader',
      (tester) async {
        final reader = await mount(tester, size, home: true);
        await tester.tap(button('关于'));
        await tester.pumpAndSettle();
        expect(find.byType(AppearancePanel), findsNothing);
        final version = [appBuildName, appBuildNumber].nonNulls.join('+');
        expect(appBuildName, isNotEmpty);
        expect(find.text('v$version'), findsOneWidget);
        expect(find.text('© 2026 uniquejava'), findsOneWidget);
        expect(
          find.text('github.com/uniquejava/EggplantMarkdown'),
          findsOneWidget,
        );
        final link = find.ancestor(
          of: find.text('github.com/uniquejava/EggplantMarkdown'),
          matching: find.byType(ReaderRow),
        );
        expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
        await tester.tap(button('关闭关于'));
        await tester.pumpAndSettle();
        await tester.tap(button('设置'));
        await tester.pumpAndSettle();
        expect(find.text('关于 EggplantMarkdown'), findsNothing);
        expect(find.text('外观主题'), findsOneWidget);
        expect(
          tester.widget<ShadSwitch>(find.byType(ShadSwitch)).value,
          isTrue,
        );
        await tester.tap(find.byType(ShadSwitch));
        await tester.pumpAndSettle();
        expect(reader.preferences.resumeOnStartup, isFalse);
        await tester.tap(find.text('浅色 · 纸墨'));
        await tester.pumpAndSettle();
        expect(reader.preferences.isDark, isFalse);
        await tester.tap(button('关闭设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开文件夹'));
        await tester.pumpAndSettle();
        final document = reader.relPath;
        await tester.tap(button('阅读设置'));
        await tester.pumpAndSettle();
        expect(find.text('设置与关于'), findsNothing);
        expect(find.text('外观主题'), findsOneWidget);
        expect(find.text('关于 EggplantMarkdown'), findsNothing);
        expect(
          tester.widget<ShadSwitch>(find.byType(ShadSwitch)).value,
          isFalse,
        );
        await tester.tapAt(const Offset(10, 60));
        await tester.pumpAndSettle();
        await tester.tap(button('关于'));
        await tester.pumpAndSettle();
        expect(find.text('v$version'), findsOneWidget);
        expect(find.byType(AppearancePanel), findsNothing);
        String? copied;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'];
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await tester.tap(button('复制仓库地址'));
        await tester.pumpAndSettle();
        expect(copied, 'https://github.com/uniquejava/EggplantMarkdown');
        expect(find.text('已复制仓库地址'), findsOneWidget);
        await tester.tap(button('关闭关于'));
        await tester.pumpAndSettle();
        expect(find.byType(AppearancePanel), findsNothing);
        expect(reader.relPath, document);
      },
    );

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
        final bodyRectBeforeOutline = tester.getRect(
          find.byKey(const ValueKey('body')),
        );
        if (!wide) {
          await tester.tapAt(Offset(size.width - 5, 200));
          await tester.pumpAndSettle();
          await tester.tap(button(phone ? '本文大纲' : '切换大纲'));
          await tester.pumpAndSettle();
        } else {
          await tester.tap(button('切换大纲'));
          await tester.pumpAndSettle();
          expect(find.byType(OutlinePanel), findsNothing);
          expect(
            tester.getRect(find.byKey(const ValueKey('body'))),
            bodyRectBeforeOutline,
          );
          await tester.tap(button('切换大纲'));
          await tester.pumpAndSettle();
          expect(
            tester.getRect(find.byKey(const ValueKey('body'))),
            bodyRectBeforeOutline,
          );
        }
        expect(find.byType(OutlinePanel), findsOneWidget);
        await tester.tap(find.text('完整示例'));
        await tester.pumpAndSettle();
        expect(reader.activeHeading, '完整示例');
        await tester.tap(button('阅读设置'));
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
    'narrow phones keep About and open the outline from the article title',
    (tester) async {
      final reader = await mount(tester, const Size(320, 680));
      expect(button('关于').hitTestable(), findsOneWidget);
      expect(button('阅读设置').hitTestable(), findsOneWidget);
      expect(button('本文大纲'), findsNothing);
      await tester.tap(find.text(reader.title));
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'rotation retains the reading surface and respects phone touch targets',
    (tester) async {
      final reader = await mount(tester, const Size(390, 844));
      final surface = tester.element(find.text('WebView stub'));
      for (final label in ['目录', '后退', '阅读设置', '本文大纲', '文内查找', '关于']) {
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

  testWidgets(
    'Android and macOS keep the original typography and page width',
    (tester) async {
      final reader = await mount(tester, const Size(1920, 1000));
      final prefs = reader.preferences;
      expect(prefs.effectiveFontSize(599.9), 15);
      expect(prefs.effectiveFontSize(600), 14);
      expect(prefs.effectiveFontSize(1920), 14);
      expect(prefs.maxPageWidth(1920, gutter: 48, isSource: false), 840);
      expect(tester.getSize(find.byType(DirectoryPanel)).width, 260);
      expect(tester.getSize(find.byType(OutlinePanel)).width, 276);
      expectSidebarSizes(tester, directory: 13.5, outline: 12.5);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'Windows scales centered pages with text and preserves full width mode',
    (tester) async {
      final reader = await mount(tester, const Size(2560, 1353));
      double? pageWidth({bool source = false}) =>
          reader.preferences.maxPageWidth(2560, gutter: 48, isSource: source);
      expect(reader.preferences.effectiveFontSize(360), 17);
      expect(pageWidth(), 1116);
      expect(pageWidth(source: true), isNull);
      expect(tester.getSize(find.byType(DirectoryPanel)).width, 320);
      expect(tester.getSize(find.byType(OutlinePanel)).width, 304);
      expectSidebarSizes(tester, directory: 15, outline: 14);
      await tester.tap(button('阅读设置'));
      await tester.pumpAndSettle();
      expect(find.text('17px'), findsOneWidget);
      expect(find.text('恢复默认'), findsNothing);
      await tester.tap(find.text('A+'));
      await tester.pumpAndSettle();
      expect(find.text('18px'), findsOneWidget);
      expect(pageWidth(), 1176);
      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(pageWidth(), 1116);
      await tester.tap(find.text('铺满窗口'));
      await tester.pumpAndSettle();
      expect(pageWidth(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('Windows text area grows continuously with both sidebars open', (
    tester,
  ) async {
    final reader = await mount(tester, const Size(1799, 900));
    reader.setFontSize(20);
    await tester.pumpAndSettle();
    double previous = 0;
    for (final width in [
      1024,
      1117,
      1118,
      1357,
      1358,
      1799,
      1800,
      1920,
      2560,
    ]) {
      tester.view.physicalSize = Size(width.toDouble(), 900);
      await tester.pumpAndSettle();
      final available = tester
          .getSize(find.byKey(const ValueKey('body')))
          .width;
      final gutter = ReaderMetrics.gutter(tester.view.physicalSize, available);
      final maxWidth = reader.preferences.maxPageWidth(
        width.toDouble(),
        gutter: gutter,
        isSource: false,
      )!;
      final textWidth = available.clamp(0.0, maxWidth) - 2 * gutter;
      // Two 1dp dividers also take up space between the three columns.
      if (width == 1920) expect(textWidth, 1198);
      expect(textWidth, greaterThanOrEqualTo(previous), reason: 'width $width');
      previous = textWidth;
    }
    expect(previous, 1200);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'Windows places caption buttons beside the toolbar and reports only the title as draggable',
    (tester) async {
      const channel = MethodChannel('com.eggplant.markdown/window');
      final commands = <String>[];
      late Map<String, int> bounds;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'layout') {
          bounds = Map<String, int>.from(call.arguments as Map);
        } else {
          commands.add(call.method);
        }
        return null;
      });
      final reader = await mount(tester, const Size(1240, 720), home: true);
      final buttons = find.descendant(
        of: find.byType(WindowsFrame),
        matching: find.byType(IconButton),
      );
      expect(bounds, {
        'dragLeft': 0,
        'dragRight': 1102,
        'height': 44,
        'maximizeLeftInset': 92,
        'maximizeRightInset': 46,
      });
      tester.view.devicePixelRatio = 1.25;
      await tester.pumpAndSettle();
      expect(bounds['maximizeLeftInset'], 115);
      expect(bounds['maximizeRightInset'], 57);
      tester.view.devicePixelRatio = 1.5;
      await tester.pumpAndSettle();
      expect(bounds, {
        'dragLeft': 0,
        'dragRight': 1033,
        'height': 66,
        'maximizeLeftInset': 138,
        'maximizeRightInset': 69,
      });
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      for (final label in ['最小化', '最大化', '关闭窗口']) {
        await tester.tap(find.bySemanticsLabel(label));
        await tester.pumpAndSettle();
      }
      expect(commands, ['minimize', 'toggleMaximize', 'close']);

      await tester.tap(find.text('打开文件夹'));
      await tester.pumpAndSettle();
      await reader.openDocument(chapter);
      await tester.pumpAndSettle();
      for (final width in [1240.0, 760.0, 600.0, 599.0, 360.0]) {
        tester.view.physicalSize = Size(width, 510);
        await tester.pumpAndSettle();
        final drag = tester.getRect(find.byType(WindowDragArea));
        final lastTool = button('关于');
        expect(
          find.descendant(
            of: find.byType(WindowDragArea),
            matching: find.byType(Text),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(WindowDragArea),
            matching: find.text(reader.title),
          ),
          findsOneWidget,
        );
        expect(drag.width, greaterThan(40));
        expect(bounds['dragLeft'], drag.left.ceil());
        expect(bounds['dragRight'], drag.right.ceil());
        expect(
          bounds['dragLeft'],
          greaterThanOrEqualTo(tester.getTopRight(button('目录')).dx),
        );
        expect(
          bounds['dragRight'],
          lessThanOrEqualTo(tester.getTopLeft(button('文内查找')).dx),
        );
        expect(
          tester.getTopRight(lastTool).dx,
          lessThan(tester.getTopLeft(buttons.first).dx),
        );
        expect(
          tester.getCenter(lastTool).dy,
          tester.getCenter(buttons.first).dy,
        );
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('body'))).dy,
          width < 600 ? 46 : 44,
        );
      }
      await tester.tap(button('文内查找'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(button('关闭查找')).shortestSide,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(button('关闭查找'));
      await tester.pumpAndSettle();
      await tester.tap(button('目录'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(DirectoryPanel)).dy,
        greaterThanOrEqualTo(44),
      );
      await tester.tapAt(const Offset(355, 225));
      await tester.pumpAndSettle();
      await reader.openLink('starter/main.blood');
      await tester.pumpAndSettle();
      expect(
        bounds['dragLeft'],
        greaterThanOrEqualTo(tester.getTopRight(button('返回文章')).dx),
      );
      expect(
        bounds['dragRight'],
        lessThanOrEqualTo(tester.getTopLeft(button('复制全文')).dx),
      );
      expect(
        tester.getTopRight(button('复制全文')).dx,
        lessThan(tester.getTopLeft(buttons.first).dx),
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'Windows keeps the document below the toolbar across resize breakpoints',
    (tester) async {
      final reader = await mount(tester, const Size(1240, 720));
      final surface = find.byKey(const ValueKey('body'));
      final original = tester.element(surface);
      for (final width in [1024.0, 1023.0, 600.0, 599.0, 360.0, 1240.0]) {
        tester.view.physicalSize = Size(width, 510);
        await tester.pumpAndSettle();
        expect(tester.element(surface), same(original));
        expect(
          tester.getTopLeft(surface).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(button('目录')).dy),
        );
        final panels = width >= 1024 ? findsOneWidget : findsNothing;
        expect(find.byType(DirectoryPanel), panels);
        expect(find.byType(OutlinePanel), panels);
        expect(reader.relPath, chapter);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('reopening a recent document keeps the directory closed', (
    tester,
  ) async {
    await mount(tester, const Size(1240, 820));
    await tester.tap(button('目录'));
    await tester.pumpAndSettle();
    expect(find.byType(DirectoryPanel), findsNothing);
    await tester.tap(button('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('learn-blood'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(find.byType(DirectoryPanel), findsNothing);
    expect(find.byType(OutlinePanel), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'a fresh reader restores sidebar choices, ignoring drawers and focus mode',
    (tester) async {
      const wide = Size(1240, 820);
      final reader = await mount(tester, wide);
      await tester.tap(button('切换大纲'));
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsNothing);

      tester.view.physicalSize = const Size(820, 820);
      await tester.pumpAndSettle();
      await tester.tap(button('切换大纲'));
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsOneWidget);
      await tester.tapAt(const Offset(40, 240));
      await tester.pumpAndSettle();
      tester.view.physicalSize = wide;
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsNothing);

      await tester.tap(button('专注模式'));
      await tester.pumpAndSettle();
      expect(find.byType(DirectoryPanel), findsNothing);
      reader.setFontSize(18);
      await tester.pumpWidget(const SizedBox.shrink());
      await (await SharedPreferences.getInstance()).reload();
      final restored = await mount(tester, wide, resetPreferences: false);
      expect(restored.preferences.fontSize, 18);
      expect(find.byType(DirectoryPanel), findsOneWidget);
      expect(find.byType(OutlinePanel), findsNothing);
      expect(tester.widget<ReaderButton>(button('切换大纲')).active, isFalse);

      await tester.tap(button('切换大纲'));
      await tester.pumpAndSettle();
      expect(restored.store.preferences.showOutline, isTrue);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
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
    expect(find.byType(OutlinePanel), findsOneWidget);
    final bodyBefore = tester.getRect(find.byKey(const ValueKey('body')));
    await tester.tap(button('切换大纲'));
    await tester.pumpAndSettle();
    expect(find.byType(OutlinePanel), findsNothing);
    expect(tester.getRect(find.byKey(const ValueKey('body'))), bodyBefore);
    await tester.tap(button('切换大纲'));
    await tester.pumpAndSettle();
    expect(find.byType(OutlinePanel), findsOneWidget);
    expect(tester.getRect(find.byKey(const ValueKey('body'))), bodyBefore);
    // Clicking the title bar on desktop must not toggle the right outline panel.
    expect(find.text(reader.workspace!.name), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byType(ReaderToolbar),
        matching: find.text(reader.title),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OutlinePanel), findsOneWidget);
    await tester.tap(button('专注模式'));
    await tester.pumpAndSettle();
    expect(find.byType(OutlinePanel), findsNothing);
    await tester.tap(button('退出专注'));
    await tester.pumpAndSettle();
    expect(find.byType(DirectoryPanel), findsNothing);
    expect(find.byType(OutlinePanel), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(OutlinePanel), findsNothing);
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

  testWidgets(
    'macOS title bar double-click zooms and appearance syncs native chrome',
    (tester) async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(WindowChrome.channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(() {
        WindowChrome.alwaysOnTop.value = false;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(WindowChrome.channel, null);
      });

      final reader = await mount(tester, const Size(1240, 820));
      List<MethodCall> syncCalls() =>
          calls.where((c) => c.method == 'syncAppearance').toList();
      List<bool> pinCalls() => calls
          .where((c) => c.method == 'setAlwaysOnTop')
          .map((c) => c.arguments as bool)
          .toList();
      int doubleClicks() =>
          calls.where((c) => c.method == 'titleBarDoubleClick').length;

      expect(syncCalls(), isNotEmpty);
      expect(syncCalls().last.arguments, {
        'isDark': true,
        'canvasColor': ReaderColors.dark.canvasBg.toARGB32(),
        'readerColor': ReaderColors.dark.readerBg.toARGB32(),
      });

      // Single click on title bar must not zoom or toggle the outline panel.
      final titleText = find.descendant(
        of: find.byType(ReaderToolbar),
        matching: find.text(reader.title),
      );
      await tester.tap(titleText);
      await tester.pump(const Duration(milliseconds: 350));
      expect(doubleClicks(), 0);
      expect(find.byType(OutlinePanel), findsOneWidget);

      // Double-clicking the title bar invokes native titleBarDoubleClick.
      final titlePos = tester.getCenter(titleText);
      await tester.tapAt(titlePos);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(titlePos);
      await tester.pumpAndSettle();
      expect(doubleClicks(), 1);
      expect(find.byType(OutlinePanel), findsOneWidget);

      // Double-clicking a toolbar button (enabled or disabled) must not zoom.
      for (final label in ['切换大纲', '前进']) {
        final pos = tester.getCenter(button(label));
        await tester.tapAt(pos);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(pos);
        await tester.pumpAndSettle();
      }
      expect(doubleClicks(), 1);

      // Pin button stays left of the outline toggle and syncs across screens.
      expect(button('置顶窗口'), findsOneWidget);
      expect(
        tester.getRect(button('切换大纲')).left,
        greaterThan(tester.getRect(button('置顶窗口')).right),
      );
      await tester.tap(button('置顶窗口'));
      await tester.pumpAndSettle();
      expect(pinCalls(), [true]);
      expect(button('取消置顶'), findsOneWidget);

      // Floating outline exposes its header close button and can reopen cleanly.
      expect(find.byType(OutlinePanel), findsOneWidget);
      await tester.tap(button('关闭大纲'));
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsNothing);
      await tester.tap(button('切换大纲'));
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsOneWidget);
      await tester.tap(button('关闭大纲'));
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsNothing);

      // On medium macOS widths where the outline opens as an endDrawer over the
      // title bar, the close button aligns vertically with the title bar toggle.
      tester.view.physicalSize = const Size(820, 900);
      await tester.pumpAndSettle();
      final toggleRect = tester.getRect(button('切换大纲'));
      await tester.tapAt(toggleRect.center);
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsOneWidget);
      expect(tester.getRect(button('关闭大纲')).top, toggleRect.top);
      expect(tester.getRect(button('关闭大纲')).bottom, toggleRect.bottom);
      await tester.tap(button('关闭大纲'));
      await tester.pumpAndSettle();
      expect(find.byType(OutlinePanel), findsNothing);
      tester.view.physicalSize = const Size(1240, 820);
      await tester.pumpAndSettle();

      // Source viewer bar title area also supports double-click zoom and keeps pin state.
      await reader.openLink('starter/main.blood');
      await tester.pumpAndSettle();
      expect(button('取消置顶'), findsOneWidget);
      final sourcePos = tester.getCenter(find.text(reader.relPath));
      await tester.tapAt(sourcePos);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(sourcePos);
      await tester.pumpAndSettle();
      expect(doubleClicks(), 2);

      // Switching theme syncs light colors to the native window & WKWebView.
      reader.setPreferences(reader.preferences.copyWith(isDark: false));
      await tester.pumpAndSettle();
      expect(syncCalls().last.arguments, {
        'isDark': false,
        'canvasColor': ReaderColors.light.canvasBg.toARGB32(),
        'readerColor': ReaderColors.light.readerBg.toARGB32(),
      });

      // Home screen top title strip supports double-click zoom and unpinning.
      await reader.home();
      await tester.pumpAndSettle();
      expect(button('取消置顶'), findsOneWidget);
      await tester.tap(button('取消置顶'));
      await tester.pumpAndSettle();
      expect(pinCalls(), [true, false]);
      expect(button('置顶窗口'), findsOneWidget);
      final homeTitlePos = tester.getCenter(
        find.byKey(const ValueKey('homeTitleBar')),
      );
      await tester.tapAt(homeTitlePos);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(homeTitlePos);
      await tester.pumpAndSettle();
      expect(doubleClicks(), 3);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'directory completion check auto-checks on scroll and toggles without navigating',
    (tester) async {
      final reader = await mount(tester, const Size(1240, 820));
      expect(reader.relPath, chapter);
      expect(find.bySemanticsLabel('标记已读 给同一本书换运费'), findsOneWidget);
      expect(find.bySemanticsLabel('标记已读 下载'), findsOneWidget);

      // Scrolling down to the bottom auto-checks the active chapter.
      reader.handleMessage({
        'type': 'scroll',
        'y': 980,
        'direction': 'down',
        'progress': 1.0,
        'atBottom': true,
        'userScrolled': true,
        'movedDown': true,
      });
      await tester.pumpAndSettle();
      expect(reader.isCompleted(chapter), isTrue);
      expect(find.bySemanticsLabel('取消已读 给同一本书换运费'), findsOneWidget);

      // Clicking another chapter's check toggles it without changing the open doc.
      await tester.tap(find.bySemanticsLabel('标记已读 下载'));
      await tester.pumpAndSettle();
      expect(reader.isCompleted('08-download/README.md'), isTrue);
      expect(reader.relPath, chapter);
      expect(find.bySemanticsLabel('取消已读 下载'), findsOneWidget);

      // Clicking again unchecks it without navigating.
      await tester.tap(find.bySemanticsLabel('取消已读 下载'));
      await tester.pumpAndSettle();
      expect(reader.isCompleted('08-download/README.md'), isFalse);
      expect(reader.relPath, chapter);

      // Screen reader / semantic tap action activates the check without navigating.
      final semanticsHandle = tester.ensureSemantics();
      try {
        tester.semantics.tap(find.semantics.byLabel('标记已读 下载'));
        await tester.pumpAndSettle();
        expect(reader.isCompleted('08-download/README.md'), isTrue);
        expect(reader.relPath, chapter);
      } finally {
        semanticsHandle.dispose();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'phone directory completion check has 48dp touch target and keeps drawer open',
    (tester) async {
      final reader = await mount(tester, const Size(390, 844));
      await tester.tap(button('目录'));
      await tester.pumpAndSettle();
      final checkFinder = find.bySemanticsLabel('标记已读 下载');
      expect(checkFinder, findsOneWidget);
      final checkSize = tester.getSize(checkFinder);
      expect(checkSize.width, greaterThanOrEqualTo(48));
      expect(checkSize.height, greaterThanOrEqualTo(48));

      await tester.tap(checkFinder);
      await tester.pumpAndSettle();
      expect(reader.isCompleted('08-download/README.md'), isTrue);
      expect(reader.relPath, chapter);
      expect(find.byType(DirectoryPanel), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'directory right-click menu reveals files and folders, copies paths, and toggles completion on macOS',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1240, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});

      final workspace = _LocalMemoryWorkspace()
        ..files.clear()
        ..files.addAll({
          'README.md': '# 首页',
          'guides/intro.md': '# 快速开始',
          'guides/tips.md': '# 进阶技巧',
        });

      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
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

      final revealed = <String>[];
      final reader = ReaderController(
        await PersistenceStore.open(),
        openFs: (_) => workspace,
        revealFile: (path) async {
          revealed.add(path);
          return true;
        },
      );
      addTearDown(reader.dispose);
      await reader.openWorkspace(workspace.record);

      await tester.pumpWidget(
        EggplantMarkdown(
          controller: reader,
          webViewBuilder: (_) => const Center(child: Text('WebView stub')),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> rightClick(Finder target) async {
        final center = tester.getCenter(target);
        final gesture = await tester.startGesture(
          center,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.up();
        await tester.pumpAndSettle();
      }

      final fileItem = find.descendant(
        of: find.byType(DirectoryPanel),
        matching: find.text('快速开始'),
      );
      await rightClick(fileItem);
      expect(find.text('在访达中显示'), findsOneWidget);
      expect(find.text('复制路径'), findsOneWidget);
      expect(find.text('复制相对路径'), findsOneWidget);
      expect(find.text('刷新'), findsOneWidget);
      expect(find.text('标记为已读'), findsNothing);
      expect(find.text('取消已读'), findsNothing);
      expect(find.text('在 GitHub 中打开'), findsNothing);

      await tester.tap(find.text('在访达中显示'));
      await tester.pumpAndSettle();
      expect(find.text('在访达中显示'), findsNothing);
      expect(revealed, ['/books/learn-blood/guides/intro.md']);

      await rightClick(fileItem);
      await tester.tap(find.text('复制路径'));
      await tester.pumpAndSettle();
      expect(copiedText, '/books/learn-blood/guides/intro.md');
      expect(reader.message, '已复制路径');

      await rightClick(fileItem);
      await tester.tap(find.text('复制相对路径'));
      await tester.pumpAndSettle();
      expect(copiedText, 'guides/intro.md');
      expect(reader.message, '已复制相对路径');

      await rightClick(fileItem);
      expect(find.text('复制相对路径'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('复制相对路径'), findsNothing);

      final folderItem = find.descendant(
        of: find.byType(DirectoryPanel),
        matching: find.text('guides'),
      );
      await rightClick(folderItem);
      expect(find.text('在访达中显示'), findsOneWidget);
      expect(find.text('复制路径'), findsOneWidget);
      expect(find.text('复制相对路径'), findsOneWidget);
      expect(find.text('刷新'), findsOneWidget);
      expect(find.text('标记为已读'), findsNothing);
      expect(find.text('取消已读'), findsNothing);

      await tester.tap(find.text('在访达中显示'));
      await tester.pumpAndSettle();
      expect(revealed.last, '/books/learn-blood/guides');
      reader.dismissStatus();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'directory right-click menu uses Explorer label on Windows',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1240, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});

      final workspace = _LocalMemoryWorkspace()
        ..files.clear()
        ..files.addAll({'README.md': '# Windows Home'});

      final revealed = <String>[];
      final reader = ReaderController(
        await PersistenceStore.open(),
        openFs: (_) => workspace,
        revealFile: (path) async {
          revealed.add(path);
          return true;
        },
      );
      addTearDown(reader.dispose);
      await reader.openWorkspace(workspace.record);

      await tester.pumpWidget(
        EggplantMarkdown(
          controller: reader,
          webViewBuilder: (_) => const Center(child: Text('WebView stub')),
        ),
      );
      await tester.pumpAndSettle();

      final item = find.descendant(
        of: find.byType(DirectoryPanel),
        matching: find.text('Windows Home'),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(item),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('在文件资源管理器中显示'), findsOneWidget);
      expect(find.text('在访达中显示'), findsNothing);
      await tester.tap(find.text('在文件资源管理器中显示'));
      await tester.pumpAndSettle();
      expect(revealed, ['/books/learn-blood/README.md']);
      reader.dismissStatus();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'directory context menu dismisses on responsive resize, supports keyboard activation, and applies advertised completion state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1240, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});

      final workspace = _LocalMemoryWorkspace()
        ..files.clear()
        ..files.addAll({
          'README.md': '# 首页',
          'guides/intro.md': '# 快速开始',
        });

      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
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

      final reader = ReaderController(
        await PersistenceStore.open(),
        openFs: (_) => workspace,
        revealFile: (_) async => true,
      );
      addTearDown(reader.dispose);
      await reader.openWorkspace(workspace.record);

      await tester.pumpWidget(
        EggplantMarkdown(
          controller: reader,
          webViewBuilder: (_) => const Center(child: Text('WebView stub')),
        ),
      );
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

      final fileItem = find.descendant(
        of: find.byType(DirectoryPanel),
        matching: find.text('快速开始'),
      );

      // Keyboard ArrowDown + Enter activates menu item cleanly.
      await rightClick(fileItem);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(copiedText, 'guides/intro.md');
      expect(find.text('复制相对路径'), findsNothing);

      // Resizing below 1024dp disposes the sidebar and dismisses the open menu cleanly.
      await rightClick(fileItem);
      expect(find.text('在访达中显示'), findsOneWidget);
      tester.view.physicalSize = const Size(820, 900);
      await tester.pumpAndSettle();
      expect(find.text('在访达中显示'), findsNothing);
      reader.dismissStatus();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'phone drawer long-press opens directory actions and closes drawer so status feedback stays visible',
    (tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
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

      final reader = await mount(tester, const Size(390, 844));
      await tester.tap(button('目录'));
      await tester.pumpAndSettle();
      final item = find.descendant(
        of: find.byType(DirectoryPanel),
        matching: find.text('下载'),
      );
      await tester.longPress(item);
      await tester.pumpAndSettle();

      expect(find.text('复制相对路径'), findsOneWidget);
      expect(find.text('刷新'), findsOneWidget);
      expect(find.text('标记为已读'), findsNothing);
      expect(find.text('取消已读'), findsNothing);
      expect(find.text('在访达中显示'), findsNothing);
      final menuTileSize = tester.getSize(
        find.ancestor(
          of: find.text('刷新'),
          matching: find.byType(GestureDetector),
        ).first,
      );
      expect(menuTileSize.height, greaterThanOrEqualTo(48));

      await tester.tap(find.text('复制相对路径'));
      await tester.pumpAndSettle();
      expect(copiedText, '08-download/README.md');
      expect(find.byType(DirectoryPanel), findsNothing);
      expect(find.text('已复制相对路径'), findsOneWidget);

      await tester.tap(button('目录'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(DirectoryPanel), matching: button('刷新')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DirectoryPanel), findsNothing);
      expect(find.text('已刷新目录和文档'), findsOneWidget);
      reader.dismissStatus();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'directory panel refresh menu and header button discover new files and reload content',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1240, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});

      final workspace = _LocalMemoryWorkspace()
        ..files.clear()
        ..files.addAll({
          'README.md': '# 首页',
          'guides/intro.md': '# 快速开始',
        });

      final reader = ReaderController(
        await PersistenceStore.open(),
        openFs: (_) => workspace,
      );
      addTearDown(reader.dispose);
      await reader.openWorkspace(workspace.record);

      await tester.pumpWidget(
        EggplantMarkdown(
          controller: reader,
          webViewBuilder: (_) => const SizedBox.expand(),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> rightClickAt(Offset position) async {
        final gesture = await tester.startGesture(
          position,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.up();
        await tester.pumpAndSettle();
      }

      // 1. Add a new file externally and refresh via node right-click menu.
      workspace.files['guides/new-doc.md'] = '# 新增文档';
      final folderItem = find.descendant(
        of: find.byType(DirectoryPanel),
        matching: find.text('guides'),
      );
      await rightClickAt(tester.getCenter(folderItem));
      expect(find.text('刷新'), findsOneWidget);

      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(DirectoryPanel),
          matching: find.text('新增文档'),
        ),
        findsOneWidget,
      );
      expect(reader.message, '已刷新目录和文档');

      // 2. Add another file and refresh via empty-area right-click menu.
      workspace.files['guides/empty-click.md'] = '# 空白处刷新';
      final panelRect = tester.getRect(find.byType(DirectoryPanel));
      await rightClickAt(Offset(panelRect.center.dx, panelRect.bottom - 40));
      expect(find.text('刷新'), findsOneWidget);
      expect(find.text('复制相对路径'), findsNothing);

      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(DirectoryPanel),
          matching: find.text('空白处刷新'),
        ),
        findsOneWidget,
      );

      // 3. Update current file content and refresh via header refresh button.
      workspace.files['README.md'] = '# 更新后的首页';
      await tester.tap(button('刷新'));
      await tester.pumpAndSettle();
      expect(reader.title, '更新后的首页');
      expect(reader.content, '# 更新后的首页');
      reader.dismissStatus();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}

class _LocalMemoryWorkspace extends MemoryWorkspace {
  @override
  bool get supportsLocalPath => true;

  @override
  Future<String?> resolveLocalPath(String relPath) async =>
      '${record.location}/$relPath';
}
