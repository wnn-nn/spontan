/// Shared in-session visibility snapshot. Reset by SessionData on account changes.
/// Histories are reconciled through their own authoritative proposal endpoint.
class EventCacheScope {
  EventCacheScope._();
  static int revision = 0;
  static Set<String>? _visibleIds;
  static final Set<String> _deletedIds = {};
  static final Set<String> _missingIds = {};

  static bool isDeleted(String id) => _deletedIds.contains(id);
  static bool canApplySave(String id) =>
      !isDeleted(id) && !_missingIds.contains(id);
  static bool isVisible(String id) =>
      !isDeleted(id) && (_visibleIds == null || _visibleIds!.contains(id));

  static void snapshot(Set<String> ids) {
    revision++;
    if (_visibleIds != null) _missingIds.addAll(_visibleIds!.difference(ids));
    _missingIds.removeAll(ids);
    _visibleIds = Set.of(ids)..removeAll(_deletedIds);
  }

  static void saved(String id) {
    if (canApplySave(id)) _visibleIds?.add(id);
  }

  static void deleted(String id) {
    revision++;
    _deletedIds.add(id);
    _visibleIds?.remove(id);
  }

  static void reset() {
    revision++;
    _visibleIds = null;
    _deletedIds.clear();
    _missingIds.clear();
  }
}
