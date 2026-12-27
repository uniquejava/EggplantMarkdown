import 'dart:convert';

final _parts = RegExp(r'\d+|\D+');
final _leadingZeros = RegExp(r'^0+(?=\d)');

int naturalCompare(String left, String right) {
  final a = _parts.allMatches(left.toLowerCase()).iterator;
  final b = _parts.allMatches(right.toLowerCase()).iterator;
  while (a.moveNext()) {
    if (!b.moveNext()) return 1;
    var x = a.current[0]!, y = b.current[0]!;
    if (x == y) continue;
    if (x.startsWith(RegExp('[0-9]')) && y.startsWith(RegExp('[0-9]'))) {
      x = x.replaceFirst(_leadingZeros, '');
      y = y.replaceFirst(_leadingZeros, '');
      if (x.length != y.length) return x.length.compareTo(y.length);
    }
    final order = x.compareTo(y);
    if (order != 0) return order;
  }
  return b.moveNext() ? -1 : 0;
}

final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final _heading = RegExp(r'^ {0,3}#[ \t]+(.+)$');

String? extractFirstH1(String markdown) {
  final lines = const LineSplitter().convert(
    markdown.replaceFirst(RegExp(r'^\uFEFF'), ''),
  );
  var start = 0;
  if (lines.isNotEmpty && lines.first.trimRight() == '---') {
    final end = lines.indexWhere((line) => line.trimRight() == '---', 1);
    if (end != -1) start = end + 1;
  }
  String? open;
  for (final line in lines.skip(start)) {
    final fence = _fence.firstMatch(line);
    if (fence != null) {
      final marker = fence[1]!;
      if (open == null) {
        open = marker;
      } else if (marker.startsWith(open) && fence[2]!.trim().isEmpty) {
        open = null;
      }
      continue;
    }
    if (open != null) continue;
    final heading = _heading
        .firstMatch(line)?[1]
        ?.replaceFirst(RegExp(r'\s+#+\s*$'), '')
        .trim();
    if (heading != null && heading.isNotEmpty) return heading;
  }
  return null;
}
