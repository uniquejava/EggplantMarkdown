import 'dart:convert';

import 'package:eggplant_markdown/domain/document_tree_builder.dart';
import 'package:eggplant_markdown/domain/history_stack.dart';
import 'package:eggplant_markdown/domain/link_resolver.dart';
import 'package:eggplant_markdown/domain/models.dart';
import 'package:eggplant_markdown/domain/natural_sort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'natural order handles padding, case, long integers and multiple runs',
    () {
      final names = ['10-a', '2-B', '02-a11', '2-A2', '1', '00003'];
      expect(names..sort(naturalCompare), [
        '1',
        '2-A2',
        '02-a11',
        '2-B',
        '00003',
        '10-a',
      ]);
      expect(naturalCompare('README', 'readme'), 0);
      expect(naturalCompare('02', '10'), lessThan(0));
      expect(naturalCompare('9' * 70, '1${'0' * 70}'), lessThan(0));
    },
  );

  test(
    'first H1 ignores YAML and fenced code including longer outer fences',
    () {
      expect(
        extractFirstH1(
          '\uFEFF---\r\n# YAML\r\n---\r\n````md\n# no\n```\n# still code\n````\n~~~rust\n# no\n~~~~\n## two\n  # 真标题 ##\n# next',
        ),
        '真标题',
      );
      expect(
        extractFirstH1('    # indented\n#no\n## subheading\n~~~\n# code'),
        isNull,
      );
      expect(extractFirstH1('# A#'), 'A#');
      expect(extractFirstH1('---\n# usable'), 'usable');
    },
  );

  group('tutorial directory', () {
    final tree = DocumentTreeBuilder().build({
      '10-next/README.md': '10 · Next',
      '09-injection/README.md': '09 · 给同一本书换运费',
      '09-injection/starter/main.blood': null,
      '09-injection/compare/hidden.txt': null,
      '09-injection/solution/main.blood': null,
      '09-injection/.blood/pkgs/README.md': 'Hidden',
      '02-second/README.md': null,
      'notes/README.md': 'Notes',
      'notes/A.markdown': 'Apples',
      'notes/deep/b.MD': 'Bananas',
      'node_modules/a.md': 'No',
      'build/x.md': 'No',
      '.git/root.md': 'No',
      'notes/build/readme.md': null,
      '.dot.md': 'No',
      '../bad.md': null,
      'README.md': '教程',
      'appendix/README.md': 'Appendix',
      'appendix/sub/a.md': null,
    });
    test('only visible markdown leaves count and only leaf README folders collapse', () {
      expect(tree.map((n) => n.displayTitle), [
        '教程',
        '02-second',
        '09 · 给同一本书换运费',
        '10 · Next',
        'appendix',
        'notes',
      ]);
      expect(tree[1].chapterNumber, '02');
      expect(tree[2].chapterNumber, '09');
      expect(tree[2].relPath, '09-injection/README.md');
      expect(tree[2].isDirectory, isFalse);
      expect(tree[4].isDirectory, isTrue);
      expect(documents(tree).length, 9);
      final roundTrip = DocumentNode.fromJson(
        jsonDecode(jsonEncode(tree.last)),
      );
      expect(roundTrip.toJson(), tree.last.toJson());
      expect(() => tree.last.children.clear(), throwsUnsupportedError);
    });
    test(
      'live matching retains the ancestor chain, supports titles and paths',
      () {
        expect(filterTree(tree, ' injection ').single, tree[2]);
        expect(filterTree(tree, '运费').single, tree[2]);
        final match = filterTree(tree, 'BANANAS').single;
        expect(match.displayTitle, 'notes');
        expect(
          match.children.single.children.single.relPath,
          'notes/deep/b.MD',
        );
        expect(filterTree(tree, 'never'), isEmpty);
        expect(filterTree(tree, '   '), same(tree));
      },
    );
  });

  group('chapter links', () {
    const current = '09-injection/README.md';
    final files = {
      'README.md',
      current,
      '08-download/README.md',
      '10-option-result/README.md',
      '09-injection/starter/main.blood',
      '09-injection/solution/main.blood',
      'verify.sh',
      '09-injection/练习 A.markdown',
      'bad.bin',
      'Makefile',
      'Dockerfile',
      '.env',
      '.gitignore',
    };
    final resolver = LinkResolver((path) async => files.contains(path));
    Future<ResolvedLink> link(String href) => resolver.resolve(current, href);
    test('Chinese anchors, back to index, and adjacent chapters', () async {
      for (final href in [
        '#动手练习',
        '#${Uri.encodeComponent("动手练习")}',
        './README.md#动手练习',
      ]) {
        final result = await link(href);
        expect(result.kind, LinkKind.anchor);
        expect(result.anchor, '动手练习');
      }
      final index = await link('../README.md#章节目录');
      expect(index.kind, LinkKind.markdown);
      expect(index.relPath, 'README.md');
      expect(index.anchor, '章节目录');
      expect((await link('../')).relPath, 'README.md');
      expect((await link('../08-download/')).relPath, '08-download/README.md');
      expect(
        (await link('./../10-option-result#示例')).relPath,
        '10-option-result/README.md',
      );
      expect(
        (await link('starter/../练习%20A.markdown?x=2#点')).relPath,
        '09-injection/练习 A.markdown',
      );
    });
    test(
      'source formats are read-only targets with an independent badge',
      () async {
        for (final file in ['starter/main.blood', 'solution/main.blood']) {
          final result = await link(file);
          expect(result.kind, LinkKind.source);
          expect(result.badge, 'blood');
          expect(result.language, 'rust');
        }
        for (final file in [
          'verify.sh',
          'Makefile',
          'Dockerfile',
          '.env',
          '.gitignore',
        ]) {
          expect((await link('../$file')).kind, LinkKind.source);
        }
        for (final ext
            in 'rs dart ts tsx js jsx py sh bash zsh json yaml yml toml sql go java kt swift c h cpp xml html css txt'
                .split(' ')) {
          expect(
            (await LinkResolver(
              (_) async => true,
            ).resolve(current, 'test.$ext')).kind,
            LinkKind.source,
          );
        }
      },
    );
    test('external links and safe failures', () async {
      for (final url in [
        'https://example.org',
        'http://example.org/a',
        'mailto:read@example.org',
      ]) {
        expect((await link(url)).kind, LinkKind.external);
      }
      for (final url in [
        'starter/',
        '../../outside.md',
        '../%2e%2e/outside.md',
        'file:///etc/passwd',
        '/abs.md',
        'javascript:void(0)',
        '../bad.bin',
        'missing.md',
        '#%ZZ',
        '',
      ]) {
        final result = await link(url);
        expect(result.kind, LinkKind.invalidLink, reason: url);
        expect(result.reason, isNotEmpty);
      }
    });
    test('single file scope never probes sibling files', () async {
      final single = LinkResolver(
        (_) async => fail('queried outside scope'),
        kind: WorkspaceKind.file,
      );
      expect(
        (await single.resolve('README.md', '../README.md')).kind,
        LinkKind.requiresFolderScope,
      );
      expect(
        (await single.resolve('README.md', './README.md#h')).kind,
        LinkKind.anchor,
      );
      expect(
        (await single.resolve('README.md', 'starter/main.blood')).kind,
        LinkKind.requiresFolderScope,
      );
    });
  });

  test('visits are immutable snapshots and scroll never pushes or invalidates forward', () {
    final history = HistoryStack()..push(const HistoryEntry('09.md'));
    final details = [2, 3];
    final first = ReadingState(
      scrollRatio: .32,
      openDetailsIndexes: details,
      blockIndex: 13,
      blockOffset: -48,
    );
    details.clear();
    history.updateState(first);
    history.push(
      HistoryEntry('09.md', state: ReadingState(anchorHeadingId: '完整示例')),
    );
    history.push(const HistoryEntry('main.blood', isSource: true));
    history.updateState(ReadingState(scrollRatio: .75));
    expect(history.length, 3);
    expect(history.back()!.state!.anchorHeadingId, '完整示例');
    expect(history.back()!.state!.openDetailsIndexes, [2, 3]);
    expect(history.back(), isNull);
    history.updateState(first);
    expect(history.canGoForward, isTrue);
    history.forward();
    expect(history.forward()!.state!.scrollRatio, .75);
    expect(history.current!.isSource, isTrue);
    history.back();
    history.push(const HistoryEntry('08.md'));
    expect(history.forward(), isNull);
    expect(
      HistoryEntry.fromJson(jsonDecode(jsonEncode(history.back()))).relPath,
      '09.md',
    );
  });
}
