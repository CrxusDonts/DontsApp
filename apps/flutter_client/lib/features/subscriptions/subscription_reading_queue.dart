import 'subscription_api.dart';
import 'subscription_models.dart';

/// The rows and cursor belong to the same list snapshot at the start of reading.
class SubscriptionReadingQueue {
  SubscriptionReadingQueue(
    this._api,
    this._scope,
    this._view,
    this._query,
    List<SubscriptionEntry> entries,
    this._cursor,
  ) : _entries = [...entries];

  final SubscriptionApi _api;
  final SubscriptionScope _scope;
  final SubscriptionView _view;
  final String? _query;
  final List<SubscriptionEntry> _entries;
  String? _cursor;
  final _excludedIds = <String>{};

  bool get hasMore => _cursor != null;
  bool loading = false;
  String? error;

  SubscriptionEntry? adjacent(String? selection, int delta) {
    final index = _entries.indexWhere((row) => row.id == selection);
    final target = index + delta;
    return index >= 0 && target >= 0 && target < _entries.length
        ? _entries[target]
        : null;
  }

  List<SubscriptionEntry> withSelectedRow(
    List<SubscriptionEntry> visible,
    SubscriptionEntry selected,
  ) {
    final selectedIndex = _entries.indexWhere((row) => row.id == selected.id);
    final visibleIds = {for (final row in visible) row.id};
    String? nextVisible;
    for (final row in _entries.skip(selectedIndex + 1)) {
      if (visibleIds.contains(row.id)) {
        nextVisible = row.id;
        break;
      }
    }
    final insertion = nextVisible == null
        ? visible.length
        : visible.indexWhere((row) => row.id == nextVisible);
    return [...visible]..insert(insertion, selected);
  }

  void excludeArrivals(Iterable<String> ids) => _excludedIds.addAll(ids);

  Future<void> loadNextPage() async {
    final cursor = _cursor;
    if (cursor == null) return;
    final page = await _api.entries(
      _scope,
      _view,
      query: _query,
      cursor: cursor,
    );
    final ids = {..._excludedIds, for (final entry in _entries) entry.id};
    _entries.addAll(page.items.where((entry) => ids.add(entry.id)));
    _cursor = page.nextCursor == cursor ? null : page.nextCursor;
  }
}
