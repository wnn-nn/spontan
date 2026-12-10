import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/services/local_database.dart';
import '../core/utils/notification_identity.dart';
import '../models/event_model.dart';
import '../models/notification_payload.dart';
import '../repositories/notification_repository.dart';

abstract interface class EventNotificationDevice {
  Future<bool> notificationsEnabled();
  Future<Map<int, Map<String, dynamic>>> pendingEventNotifications();
  Future<Set<int>> displayedNotificationIds();
  Future<void> scheduleEvent(
    int id,
    DateTime due,
    Map<String, dynamic> payload, {
    String? title,
    String? body,
  });
  Future<bool> presentEvent(
    int id,
    Map<String, dynamic> payload, {
    String? title,
    String? body,
  });
  Future<void> cancelEvent(int id);
}

/// A DATE belongs to the Jakarta calendar; device timezone never participates.
class EventReminderPlan {
  final DateTime startsAt;
  final DateTime dueAt;
  final String businessKey;
  EventReminderPlan(this.startsAt, this.dueAt, this.businessKey);

  static EventReminderPlan? forEvent(EventModel event) {
    if (!['draft', 'aktif'].contains(event.status)) return null;
    final day = DateTime.tryParse('${event.tanggalMulai}T00:00:00Z');
    if (day == null ||
        day.toIso8601String().substring(0, 10) != event.tanggalMulai) {
      return null;
    }
    final start = day.subtract(const Duration(hours: 7));
    final due = start
        .subtract(const Duration(days: 7))
        .add(const Duration(hours: 9));
    return EventReminderPlan(
      start,
      due,
      'deadline_event:${event.idPembuat}:${event.idEvent}:${event.scheduleVersion}:${event.tanggalMulai}',
    );
  }
}

class EventNotificationCoordinator {
  EventNotificationCoordinator({
    required this.device,
    required this.isCurrentOwner,
    NotificationRepository? repository,
    DateTime Function()? clock,
  }) : repository = repository ?? NotificationRepository.instance,
       clock = clock ?? DateTime.now;

  final EventNotificationDevice device;
  final bool Function(String owner) isCurrentOwner;
  final NotificationRepository repository;
  final DateTime Function() clock;
  static const storageKey = 'spontan_event_notification_state_v1';
  String? _owner;
  Map<String, Map<String, dynamic>> _states = {};
  Future<void>? _queue;
  int _generation = 0;
  bool _platformRestored = false;

  Future<void> _enqueue(Future<void> Function() action) {
    late final Future<void> next;
    next = (_queue ?? Future<void>.value()).catchError((Object _) {}).then((
      _,
    ) async {
      try {
        await action();
      } finally {
        if (identical(_queue, next)) _queue = null;
      }
    });
    _queue = next;
    return next;
  }

  Future<void> _load(String owner) async {
    if (_owner == owner) return;
    _owner = owner;
    _platformRestored = false;
    _states = {};
    final raw = LocalDatabase.instance.isReady
        ? await LocalDatabase.instance.loadEventNotificationState()
        : (await SharedPreferences.getInstance()).getString(storageKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['owner'] != owner) return;
      _states = {
        for (final entry in (decoded['events'] as Map).entries)
          entry.key.toString(): Map<String, dynamic>.from(entry.value as Map),
      };
    } catch (_) {
      _states = {};
    }
  }

  Future<void> _persist() async {
    final raw = jsonEncode({'owner': _owner, 'events': _states});
    if (LocalDatabase.instance.isReady) {
      await LocalDatabase.instance.saveEventNotificationState(raw);
    } else {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(storageKey, raw)) {
        throw StateError('Schedule state not saved');
      }
    }
  }

  Future<void> sync(
    String owner,
    List<EventModel> events, {
    bool completeSnapshot = true,
    bool restorePlatformSchedules = false,
  }) {
    final generation = _generation;
    return _enqueue(() async {
      bool current() => generation == _generation && isCurrentOwner(owner);
      if (!current()) return;
      await _load(owner);
      if (!current()) return;
      final pending = await device.pendingEventNotifications();
      final displayed = await device.displayedNotificationIds();
      final enabled = await device.notificationsEnabled();
      if (!current()) return;
      final ids = events
          .where((e) => '${e.idPembuat}' == owner)
          .map((e) => '${e.idEvent}')
          .toSet();
      if (completeSnapshot) {
        for (final id in _states.keys.toList()) {
          if (!ids.contains(id)) {
            await device.cancelEvent(_states[id]!['device_id'] as int);
            _states.remove(id);
            await repository.markEventUnavailable(id);
          }
        }
        // Recover orphan OS schedules even if the app died before saving state.
        for (final entry in pending.entries) {
          final payload = NotificationPayload.parse(entry.value);
          if (payload?.isEvent == true &&
              (payload!.ownerId != owner || !ids.contains(payload.eventId))) {
            await device.cancelEvent(entry.key);
          }
        }
      }
      for (final event in events) {
        if (!current()) return;
        if ('${event.idPembuat}' != owner || event.idEvent < 1) continue;
        final id = '${event.idEvent}';
        final previous = _states[id];
        final previousEvent = previous?['event'] is Map
            ? EventModel.fromJson(
                Map<String, dynamic>.from(previous!['event'] as Map),
              )
            : null;
        if (previousEvent != null &&
            (event.statusVersion < previousEvent.statusVersion ||
                event.scheduleVersion < previousEvent.scheduleVersion)) {
          continue;
        }
        var deviceId =
            previous?['device_id'] as int? ??
            (0x40000000 |
                (notificationDeviceId('event-reminder:$owner:$id') &
                    0x3fffffff));
        while (_states.entries.any(
              (e) => e.key != id && e.value['device_id'] == deviceId,
            ) ||
            (pending.containsKey(deviceId) &&
                pending[deviceId]!['eventId']?.toString() != id)) {
          deviceId = 0x40000000 | ((deviceId + 1) & 0x3fffffff);
        }
        final now = clock().toUtc();
        final plan = EventReminderPlan.forEvent(event);
        final key = plan?.businessKey;
        final state = <String, dynamic>{
          'event': event.toJson(),
          'device_id': deviceId,
          'key': key,
          'scheduled':
              previous?['key'] == key && previous?['scheduled'] == true,
        };
        if (previous?['key'] != key ||
            plan == null ||
            !now.isBefore(plan.startsAt)) {
          await device.cancelEvent(deviceId);
          state['scheduled'] = false;
        }
        if (!current()) return;
        if (plan != null && now.isBefore(plan.startsAt)) {
          final payload = NotificationPayload(
            type: 'event_detail',
            ownerId: owner,
            eventId: id,
            businessKey: plan.businessKey,
          ).toJson()..['expiresAt'] = plan.startsAt.toIso8601String();
          if (now.isBefore(plan.dueAt)) {
            if (!repository.wasPresented(plan.businessKey) &&
                enabled &&
                (restorePlatformSchedules ||
                    !pending.containsKey(deviceId) ||
                    previous?['key'] != key)) {
              // Write recovery intent before calling the OS. On restart, inspect
              // pending IDs before scheduling again with the same stable ID.
              _states[id] = state;
              await _persist();
              await device.scheduleEvent(
                deviceId,
                plan.dueAt,
                payload,
                title: 'Pengingat Event H-7',
                body:
                    'Event "${event.judul}" akan dimulai pada ${event.tanggalMulai}.',
              );
              state['scheduled'] = true;
            }
          } else {
            final scheduled = state['scheduled'] == true;
            repository.addNotification(
              title: 'Pengingat event',
              message:
                  'Event "${event.judul}" akan dimulai pada ${event.tanggalMulai}.',
              type: 'deadline_event',
              eventId: id,
              businessKey: plan.businessKey,
              occurredAt: scheduled ? plan.dueAt : now,
              payload: payload,
              presented:
                  scheduled ||
                  (previous?['key'] == key && displayed.contains(deviceId)),
            );
            await repository.flush();
            if (scheduled ||
                (previous?['key'] == key && displayed.contains(deviceId))) {
              await repository.markPresented(plan.businessKey);
            }
            if (!current()) return;
            // Scheduled alarms may already have shown and been dismissed; do not
            // emit a second popup just because Android has removed the request.
            if (!scheduled &&
                enabled &&
                await repository.claimPresentation(plan.businessKey)) {
              if (await device.presentEvent(
                deviceId,
                payload,
                title: 'Pengingat event',
                body:
                    'Event "${event.judul}" akan dimulai pada ${event.tanggalMulai}.',
              )) {
                await repository.markPresented(plan.businessKey);
              } else {
                await repository.releasePresentation(plan.businessKey);
              }
            }
          }
        }
        final changed =
            previousEvent != null && previousEvent.status != event.status;
        if (event.statusVersion > 0 || changed) {
          final statusKey =
              'event_status:$owner:$id:${event.statusVersion}:${event.status}';
          final payload = NotificationPayload(
            type: 'event_detail',
            ownerId: owner,
            eventId: id,
            businessKey: statusKey,
          ).toJson();
          repository.addNotification(
            title: 'Status event diperbarui',
            message: 'Status "${event.judul}" menjadi ${event.statusLabel}.',
            type: 'event_status',
            eventId: id,
            businessKey: statusKey,
            occurredAt: DateTime.tryParse(event.statusChangedAt ?? '') ?? now,
            payload: payload,
          );
          await repository.flush();
          if (!current()) return;
          if (enabled && await repository.claimPresentation(statusKey)) {
            if (await device.presentEvent(
              notificationDeviceId(statusKey) & 0x3fffffff,
              payload,
              title: 'Status event diperbarui',
              body: 'Status "${event.judul}" menjadi ${event.statusLabel}.',
            )) {
              await repository.markPresented(statusKey);
            } else {
              await repository.releasePresentation(statusKey);
            }
          }
        }
        if (!current()) return;
        _states[id] = state;
        await _persist();
      }
      if (current()) await _persist();
    });
  }

  Future<void> remove(String owner, String eventId) => _enqueue(() async {
    if (!isCurrentOwner(owner)) return;
    await _load(owner);
    final state = _states.remove(eventId);
    if (state != null) await device.cancelEvent(state['device_id'] as int);
    final pending = await device.pendingEventNotifications();
    for (final entry in pending.entries) {
      if (entry.value['ownerId'] == owner &&
          '${entry.value['eventId']}' == eventId) {
        await device.cancelEvent(entry.key);
      }
    }
    await _persist();
    await repository.markEventUnavailable(eventId);
  });

  Future<void> resume(String owner) async {
    await _queue?.catchError((Object _) {});
    if (!isCurrentOwner(owner)) return;
    await _load(owner);
    final events = [
      for (final value in _states.values)
        EventModel.fromJson(Map<String, dynamic>.from(value['event'] as Map)),
    ];
    // The plugin's pending list is persisted JSON, not an AlarmManager query.
    // Force-stop can clear OS alarms while leaving this list intact. Re-register
    // once per process with the same PendingIntent ID to repair that divergence.
    await sync(
      owner,
      events,
      completeSnapshot: false,
      restorePlatformSchedules: !_platformRestored,
    );
    if (isCurrentOwner(owner)) _platformRestored = true;
  }

  Future<void> clearSession() {
    _generation++; // Invalidates even work currently awaiting a platform call.
    return _enqueue(() async {
      for (final id in (await device.pendingEventNotifications()).keys) {
        await device.cancelEvent(id);
      }
      _owner = null;
      _platformRestored = false;
      _states = {};
      if (LocalDatabase.instance.isReady) {
        await LocalDatabase.instance.saveEventNotificationState(null);
      }
      await (await SharedPreferences.getInstance()).remove(storageKey);
    });
  }
}
