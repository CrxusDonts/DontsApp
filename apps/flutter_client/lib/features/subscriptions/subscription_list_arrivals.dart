import 'subscription_models.dart';

/// Tracks rows shown in the current source and filter and arrivals awaiting review.
class SubscriptionListArrivals {
  final _exposed = <String>{};
  final _pending = <String>{};
  DateTime? _seenThrough;

  Iterable<String> get pending => _pending;
  bool get hasPending => _pending.isNotEmpty;

  bool isArrival(SubscriptionEntry entry) {
    final watermark = _seenThrough;
    return _pending.contains(entry.id) ||
        (!_exposed.contains(entry.id) &&
            (watermark == null || entry.discoveredAt.isAfter(watermark)));
  }

  void recordExposed(
    Iterable<SubscriptionEntry> rows, {
    required bool advanceWatermark,
  }) {
    for (final row in rows) {
      _exposed.add(row.id);
      final watermark = _seenThrough;
      if (advanceWatermark &&
          (watermark == null || row.discoveredAt.isAfter(watermark))) {
        _seenThrough = row.discoveredAt;
      }
    }
  }

  void recordPending(Iterable<String> ids) {
    _pending
      ..clear()
      ..addAll(ids);
  }
}
