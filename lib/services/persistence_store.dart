import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models.dart';

class PersistenceStore {
  PersistenceStore(this._prefs);
  final SharedPreferences _prefs;
  static Future<PersistenceStore> open() async =>
      PersistenceStore(await SharedPreferences.getInstance());

  String? get gitHubLogin => _prefs.getString('github.login');
  Future<bool> saveGitHubLogin(String? login) => login == null
      ? _prefs.remove('github.login')
      : _prefs.setString('github.login', login);

  T? _read<T>(String key, T Function(Json) parse) {
    try {
      final value = _prefs.getString(key);
      return value == null ? null : parse(jsonDecode(value));
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  ReaderPreferences get preferences =>
      _read('appearance', ReaderPreferences.fromJson) ??
      const ReaderPreferences();
  Future<bool> savePreferences(ReaderPreferences value) =>
      _prefs.setString('appearance', jsonEncode(value));
  List<WorkspaceRecord> get recent {
    final records = <WorkspaceRecord>[];
    for (final value in _prefs.getStringList('recent') ?? <String>[]) {
      try {
        records.add(WorkspaceRecord.fromJson(jsonDecode(value)));
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      } on ArgumentError {
        continue;
      }
    }
    return records.take(20).toList();
  }

  Future<bool> remember(WorkspaceRecord workspace) => _save([
    workspace,
    ...recent.where((w) => w.location != workspace.location),
  ]);
  Future<bool> remove(WorkspaceRecord workspace) =>
      _save(recent.where((w) => w.location != workspace.location));
  Future<bool> _save(Iterable<WorkspaceRecord> records) =>
      _prefs.setStringList('recent', records.take(20).map(jsonEncode).toList());

  String _completedKey(String location) => 'completed.${jsonEncode(location)}';

  Set<String> completedDocuments(String location) {
    try {
      return _prefs.getStringList(_completedKey(location))?.toSet() ?? {};
    } on TypeError {
      return {};
    }
  }

  Future<bool> saveCompletedDocuments(String location, Set<String> paths) {
    final key = _completedKey(location);
    return paths.isEmpty
        ? _prefs.remove(key)
        : _prefs.setStringList(key, paths.toList()..sort());
  }

  String _key(String location, String relPath) =>
      'state.${jsonEncode([location, relPath])}';
  ReadingState? readingState(String location, String relPath) =>
      _read(_key(location, relPath), ReadingState.fromJson);
  Future<bool> saveReadingState(
    String location,
    String relPath,
    ReadingState state,
  ) => _prefs.setString(_key(location, relPath), jsonEncode(state));
}
