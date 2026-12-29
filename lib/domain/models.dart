typedef Json = Map<String, dynamic>;

enum WorkspaceKind {
  folder,
  file;

  String toJson() => name;
  static WorkspaceKind fromJson(String value) => values.byName(value);
}

class WorkspaceRecord {
  const WorkspaceRecord({
    required this.kind,
    required this.location,
    required this.name,
    this.lastDocument,
    this.lastTitle,
    this.lastSection,
    this.documentCount = 0,
    this.lastOpened = 0,
  });

  final WorkspaceKind kind;
  final String location, name;
  final String? lastDocument, lastTitle, lastSection;
  final int documentCount, lastOpened;
  bool get isFolder => kind == WorkspaceKind.folder;

  WorkspaceRecord visited(
    String path,
    String title,
    int count, {
    String? section,
  }) => WorkspaceRecord(
    kind: kind,
    location: location,
    name: name,
    lastDocument: path,
    lastTitle: title,
    lastSection: section,
    documentCount: count,
    lastOpened: DateTime.now().millisecondsSinceEpoch,
  );

  factory WorkspaceRecord.fromJson(Json json) => WorkspaceRecord(
    kind: WorkspaceKind.fromJson(json['kind']),
    location: json['location'],
    name: json['name'],
    lastDocument: json['lastDocument'],
    lastTitle: json['lastTitle'],
    lastSection: json['lastSection'],
    documentCount: json['documentCount'] ?? 0,
    lastOpened: json['lastOpened'] ?? 0,
  );

  Json toJson() => {
    'kind': kind.toJson(),
    'location': location,
    'name': name,
    'lastDocument': lastDocument,
    'lastTitle': lastTitle,
    'lastSection': lastSection,
    'documentCount': documentCount,
    'lastOpened': lastOpened,
  };
}

class DocumentNode {
  DocumentNode({
    required this.relPath,
    required this.displayTitle,
    this.chapterNumber,
    Iterable<DocumentNode> children = const [],
  }) : children = List.unmodifiable(children);
  final String relPath, displayTitle;
  final String? chapterNumber;
  final List<DocumentNode> children;
  bool get isDirectory => children.isNotEmpty;

  factory DocumentNode.fromJson(Json json) => DocumentNode(
    relPath: json['relPath'],
    displayTitle: json['displayTitle'],
    chapterNumber: json['chapterNumber'],
    children: (json['children'] as List).cast<Json>().map(
      DocumentNode.fromJson,
    ),
  );
  Json toJson() => {
    'relPath': relPath,
    'displayTitle': displayTitle,
    'chapterNumber': chapterNumber,
    'children': children.map((n) => n.toJson()).toList(),
  };
}

class HeadingItem {
  const HeadingItem({
    required this.id,
    required this.text,
    required this.level,
  });
  final String id, text;
  final int level;

  factory HeadingItem.fromJson(Json json) =>
      HeadingItem(id: json['id'], text: json['text'], level: json['level']);
  Json toJson() => {'id': id, 'text': text, 'level': level};
}

class ReadingState {
  ReadingState({
    this.anchorHeadingId = '',
    this.blockIndex,
    this.blockOffset = 0,
    this.scrollRatio = 0,
    Iterable<int> openDetailsIndexes = const [],
  }) : openDetailsIndexes = List.unmodifiable(openDetailsIndexes);

  final String anchorHeadingId;
  final int? blockIndex;
  final double blockOffset, scrollRatio;
  final List<int> openDetailsIndexes;

  factory ReadingState.fromJson(Json json) => ReadingState(
    anchorHeadingId: json['anchorHeadingId'] ?? '',
    blockIndex: json['blockIndex'] ?? json['paragraphIndex'],
    blockOffset: (json['blockOffset'] as num?)?.toDouble() ?? 0,
    scrollRatio: (json['scrollRatio'] as num?)?.toDouble().clamp(0, 1) ?? 0,
    openDetailsIndexes: (json['openDetailsIndexes'] as List? ?? []).cast<int>(),
  );

  Json toJson() => {
    'anchorHeadingId': anchorHeadingId,
    'blockIndex': blockIndex,
    'blockOffset': blockOffset,
    'scrollRatio': scrollRatio,
    'openDetailsIndexes': openDetailsIndexes,
  };
}

class HistoryEntry {
  const HistoryEntry(this.relPath, {this.isSource = false, this.state});
  final String relPath;
  final bool isSource;
  final ReadingState? state;

  HistoryEntry withState(ReadingState state) =>
      HistoryEntry(relPath, isSource: isSource, state: state);
  factory HistoryEntry.fromJson(Json json) => HistoryEntry(
    json['relPath'],
    isSource: json['isSource'] ?? false,
    state: json['state'] == null ? null : ReadingState.fromJson(json['state']),
  );
  Json toJson() => {
    'relPath': relPath,
    'isSource': isSource,
    'state': state?.toJson(),
  };
}

class ReaderPreferences {
  const ReaderPreferences({
    this.isDark = true,
    this.comfortWidth = true,
    this.showDirectory = true,
    this.showOutline = true,
    this.resumeOnStartup = true,
    this.fontSize,
  });
  final bool isDark, comfortWidth;
  final bool showDirectory, showOutline;
  final bool resumeOnStartup;
  final int? fontSize;

  ReaderPreferences copyWith({
    bool? isDark,
    bool? comfortWidth,
    bool? showDirectory,
    bool? showOutline,
    bool? resumeOnStartup,
    int? fontSize,
    bool resetSize = false,
  }) => ReaderPreferences(
    isDark: isDark ?? this.isDark,
    comfortWidth: comfortWidth ?? this.comfortWidth,
    showDirectory: showDirectory ?? this.showDirectory,
    showOutline: showOutline ?? this.showOutline,
    resumeOnStartup: resumeOnStartup ?? this.resumeOnStartup,
    fontSize: resetSize ? null : (fontSize ?? this.fontSize)?.clamp(12, 22),
  );

  factory ReaderPreferences.fromJson(Json json) => ReaderPreferences(
    isDark: json['isDark'] ?? true,
    comfortWidth: json['comfortWidth'] ?? true,
    showDirectory: json['showDirectory'] ?? true,
    showOutline: json['showOutline'] ?? true,
    resumeOnStartup: json['resumeOnStartup'] ?? true,
    fontSize: (json['fontSize'] as int?)?.clamp(12, 22),
  );
  Json toJson() => {
    'isDark': isDark,
    'comfortWidth': comfortWidth,
    'showDirectory': showDirectory,
    'showOutline': showOutline,
    'resumeOnStartup': resumeOnStartup,
    'fontSize': fontSize,
  };
}
