import 'package:flutter/foundation.dart';

import '../../models/event_model.dart';
import 'api_service.dart';
import 'auth_storage.dart';
import 'event_cache_scope.dart';
import 'event_reconciler.dart';
import 'session_data.dart';
import '../../services/notification_service.dart';

/// The current account's event list, shared by all tabs in its session.
class EventStore extends ChangeNotifier {
  EventStore({
    Future<List<EventModel>> Function()? fetchEvents,
    Future<void> Function(Set<String>)? reconcileEvents,
  }) : _fetchEvents = fetchEvents ?? ApiService.getMyEvents,
       _reconcileEvents = reconcileEvents ?? EventReconciler.snapshot {
    SessionData.registerSignOutCallback(_clearSession);
  }
  /// Store event aktif milik shell sesi berjalan agar rute deep link
  /// (`AppRoutes.eventDetail`) dapat langsung menyinkronkan mutasi event.
  static EventStore? activeInstance;

  static void bindActiveInstance(EventStore store) {
    activeInstance = store;
  }

  static void unbindActiveInstance(EventStore store) {
    if (identical(activeInstance, store)) {
      activeInstance = null;
    }
  }

  final Future<List<EventModel>> Function() _fetchEvents;
  final Future<void> Function(Set<String>) _reconcileEvents;
  List<EventModel> _items = const [];
  List<EventModel> get items => _items;

  bool loading = true;
  String? error;
  int _revision = 0;
  bool _offline = false;
  bool get showingOfflineSnapshot => _offline && _items.isNotEmpty;

  void _clearSession() {
    unbindActiveInstance(this);
    _revision++;
    _items = const [];
    loading = false;
    error = null;
    _offline = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    final revision = ++_revision;
    final epoch = AuthStorage.sessionEpoch;
    loading = true;
    error = null;
    _offline = false;
    notifyListeners();
    try {
      final events = await _fetchEvents();
      if (revision != _revision || epoch != AuthStorage.sessionEpoch) return;
      _items = List.unmodifiable(
        events.where((e) => !EventCacheScope.isDeleted(e.idEvent.toString())),
      );
      notifyListeners();
      await NotificationService.instance.onEventsConfirmed(_items);
      if (revision != _revision || epoch != AuthStorage.sessionEpoch) return;
      await _reconcileEvents(_items.map((e) => e.idEvent.toString()).toSet());
    } on ApiFailure catch (e) {
      if (e.isStaleSession ||
          revision != _revision ||
          epoch != AuthStorage.sessionEpoch) {
        return;
      }
      if (e.statusCode == 401) {
        _clearSession();
        return;
      }
      error = e.toString();
      _offline = e.statusCode == null || e.statusCode! >= 500;
    } catch (e) {
      if (revision != _revision || epoch != AuthStorage.sessionEpoch) return;
      error = e.toString();
      _offline = true;
    }
    if (revision == _revision) {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> saved(EventModel event) {
    if (!EventCacheScope.canApplySave(event.idEvent.toString())) {
      return Future.value();
    }
    EventCacheScope.saved(event.idEvent.toString());
    _revision++;
    final exists = _items.any((item) => item.idEvent == event.idEvent);
    _items = List.unmodifiable(
      exists
          ? _items.map((item) => item.idEvent == event.idEvent ? event : item)
          : [event, ..._items],
    );
    loading = false;
    error = null;
    _offline = false;
    notifyListeners();
    return Future.value();
  }

  Future<void> deleted(int id, {String disposition = 'deleted'}) async {
    _revision++;
    _items = List.unmodifiable(_items.where((item) => item.idEvent != id));
    loading = false;
    error = null;
    _offline = false;
    notifyListeners();
    await EventReconciler.deleted(id, disposition: disposition);
  }

  @override
  void dispose() {
    unbindActiveInstance(this);
    _revision++;
    SessionData.unregisterSignOutCallback(_clearSession);
    super.dispose();
  }
}
