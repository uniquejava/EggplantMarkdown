import 'models.dart';

class HistoryStack {
  final _visits = <HistoryEntry>[];
  int _index = -1;
  HistoryEntry? get current => _index < 0 ? null : _visits[_index];
  bool get canGoBack => _index > 0;
  bool get canGoForward => _index + 1 < _visits.length;
  HistoryEntry? get previous => canGoBack ? _visits[_index - 1] : null;
  HistoryEntry? get next => canGoForward ? _visits[_index + 1] : null;
  int get length => _visits.length;

  void push(HistoryEntry entry) {
    _visits.length = ++_index;
    _visits.add(entry);
  }

  void updateState(ReadingState state) {
    if (current case final entry?) _visits[_index] = entry.withState(state);
  }

  HistoryEntry? back() => canGoBack ? _visits[--_index] : null;
  HistoryEntry? forward() => canGoForward ? _visits[++_index] : null;

  /// Drop an unreadable visit without moving off the displayed document.
  void discardAdjacent({required bool forward}) {
    if (forward && canGoForward) {
      _visits.removeAt(_index + 1);
    } else if (!forward && canGoBack) {
      _visits.removeAt(--_index);
    }
  }

  void clear() {
    _visits.clear();
    _index = -1;
  }

  void reset(HistoryEntry entry) {
    clear();
    push(entry);
  }
}
