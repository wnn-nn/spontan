import 'package:flutter/foundation.dart';

import '../../models/event_model.dart';
import 'api_service.dart';

/// The current account's event list, shared by all tabs in its session.
class EventStore extends ChangeNotifier {
  List<EventModel> _items = const [];
  List<EventModel> get items => _items;

  bool loading = true;
  String? error;
  int _revision = 0;

  Future<void> refresh() async {
    final revision = ++_revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final events = await ApiService.getMyEvents();
      if (revision != _revision) return;
      _items = List.unmodifiable(events);
    } catch (e) {
      if (revision != _revision) return;
      error = e.toString();
    }
    if (revision == _revision) {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> saved(EventModel event) {
    final exists = _items.any((item) => item.idEvent == event.idEvent);
    _items = List.unmodifiable(
      exists
          ? _items.map((item) => item.idEvent == event.idEvent ? event : item)
          : [event, ..._items],
    );
    return refresh();
  }

  Future<void> deleted(int id) {
    _items = List.unmodifiable(_items.where((item) => item.idEvent != id));
    return refresh();
  }

  @override
  void dispose() {
    _revision++;
    super.dispose();
  }
}
