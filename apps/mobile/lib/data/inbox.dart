import 'package:flutter/foundation.dart';
import 'api.dart';

class Inbox extends ChangeNotifier {
  Inbox(this.api);
  final Api api;
  List<Json> rows = [];
  int unread = 0;
  int page = 0;
  bool hasMore = false;
  Object? error;
  int _generation = 0;
  bool _disposed = false;

  Map<String, String> _query(int page) => {'inbox': '1', 'page': '$page'};

  void reset() {
    _generation++;
    rows = [];
    unread = page = 0;
    hasMore = false;
    error = null;
  }

  void _apply(dynamic data, int target) {
    final batch = asRows(data is Json ? data['rows'] : data);
    if (target == 1)
      unread = data is Json
          ? data['unread'] as int
          : batch.where((r) => r['read_at'] == null).length;
    if (target == 1 &&
        page > 1 &&
        listEquals(
          rows.take(80).map((r) => r['id']).toList(),
          batch.map((r) => r['id']).toList(),
        )) {
      rows = [...batch, ...rows.skip(80)];
    } else {
      rows = target == 1 ? batch : [...rows, ...batch];
      page = target;
      hasMore = batch.length == 80;
    }
    error = null;
  }

  Future<void> load({bool more = false, bool force = false}) async {
    final version = ++_generation;
    final target = more ? page + 1 : 1;
    final query = _query(target);
    try {
      await api.restoreCache('notifications', query: query);
      if (version != _generation) return;
      final saved = api.cached('notifications', query: query);
      if (saved == null && target == 1 && page == 0) {
        final legacy =
            api.cached('notifications', query: {'page': '1'}) ??
            api.cached('notifications');
        if (legacy is List) {
          _apply(legacy, 1);
          notifyListeners();
        }
      }
      if (saved != null && !more && !force) {
        _apply(saved, target);
        notifyListeners();
      }
      final data =
          saved != null &&
              (force || !api.isFresh('notifications', query: query))
          ? await api.refresh('notifications', query: query)
          : await api.json('notifications', query: query);
      if (version != _generation) return;
      _apply(data, target);
    } catch (e) {
      if (version != _generation) return;
      if (more) {
        final saved = api.cached('notifications', query: query);
        if (saved != null) {
          _apply(saved, target);
        } else {
          error = e;
        }
      } else if (page == 0) {
        error = e;
      }
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> change({String? id, bool delete = false}) async {
    final owner = api.cacheOwner;
    await api.json(
      id == null
          ? 'notifications/read-all'
          : delete
          ? 'notifications/$id'
          : 'notifications/$id/read',
      method: delete ? 'DELETE' : 'PATCH',
    );
    if (_disposed || api.cacheOwner != owner) return;
    _generation++;
    final affected = rows.where((r) => id == null || r['id'] == id);
    unread = id == null
        ? 0
        : (unread - affected.where((r) => r['read_at'] == null).length).clamp(
            0,
            unread,
          );
    rows = [
      for (final row in rows)
        if (id != null && row['id'] != id)
          row
        else if (!delete)
          {
            ...row,
            'read_at':
                row['read_at'] ?? DateTime.now().toUtc().toIso8601String(),
          },
    ];
    notifyListeners();
    // A deletion shifts server page boundaries. Reconcile from the first page.
    if (delete || id == null) page = 0;
    await load(force: true);
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
