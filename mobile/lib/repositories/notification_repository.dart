import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/services/local_database.dart';
import '../models/app_constants.dart';
import '../models/proposal_model.dart';
import '../services/notification_service.dart';

/// Penyimpanan notifikasi in-memory + cache lokal persisten untuk modul lintas fitur (FR-M2 & PRD §2.9).
class NotificationRepository {
  static const String _storageKey = 'spontan_local_notifications_v1';
  static const String _ownerKey = 'spontan_local_owner_user_id_v1';
  static final NotificationRepository _instance = NotificationRepository._internal();
  static NotificationRepository get instance => _instance;

  factory NotificationRepository() => _instance;

  NotificationRepository._internal() {
    notifications.value = _defaultNotifications();
  }

  SharedPreferences? _prefs;
  bool get hasLocalStorage => LocalDatabase.instance.isReady || _prefs != null;

  Future<String?> getStoredOwnerIdAsync() async {
    if (LocalDatabase.instance.isReady) {
      final owner = await LocalDatabase.instance.getOwnerUserId();
      if (owner != null && owner.isNotEmpty) return owner;
    }
    return _prefs?.getString(_ownerKey);
  }

  Future<void> saveOwnerId(String userId) async {
    try {
      if (LocalDatabase.instance.isReady) {
        await LocalDatabase.instance.saveOwnerUserId(userId);
      }
      await _prefs?.setString(_ownerKey, userId);
    } catch (_) {}
  }

  final ValueNotifier<List<Map<String, dynamic>>> notifications =
      ValueNotifier<List<Map<String, dynamic>>>(const []);

  static List<Map<String, dynamic>> _defaultNotifications() => [
        {
          'title': 'Proposal Diterima!',
          'message':
              'PT Telkom Indonesia telah menyetujui proposal untuk event "Seminar Teknologi Kampus".',
          'time': '10 menit yang lalu',
          'type': 'accepted',
          'isUnread': true,
        },
        {
          'title': 'Proposal Diterima!',
          'message':
              'Bank Nagari menyetujui permohonan sponsor Dana kategori Silver.',
          'time': '2 jam yang lalu',
          'type': 'accepted',
          'isUnread': true,
        },
        {
          'title': 'Pengingat Deadline H-7',
          'message':
              'Event "Seminar Teknologi Kampus" akan berlangsung dalam 7 hari. Segera konfirmasi kebutuhan logistik.',
          'time': '1 hari yang lalu',
          'type': 'reminder',
          'isUnread': false,
        },
        {
          'title': 'Rekomendasi Sponsor Baru',
          'message':
              'Ditemukan 3 sponsor dengan kecocokan tinggi (>75%) untuk event "Festival Budaya Nusantara".',
          'time': '2 hari yang lalu',
          'type': 'matching',
          'isUnread': false,
        },
      ];

  Future<void> initLocalStorage({SharedPreferences? prefs}) async {
    try {
      _prefs = prefs ??
          await SharedPreferences.getInstance()
              .timeout(const Duration(milliseconds: 400));
    } catch (_) {}

    try {
      final useSqlite =
          prefs == null && await LocalDatabase.instance.ensureInitialized();
      if (useSqlite || LocalDatabase.instance.isReady) {
        final sqliteItems = await LocalDatabase.instance.loadNotifications();
        if (sqliteItems.isNotEmpty) {
          notifications.value = sqliteItems;
          return;
        }
        // Migrasi satu kali dari SharedPreferences lama ke SQLite
        final migrated = _loadFromPrefs();
        if (migrated) {
          await LocalDatabase.instance.replaceNotifications(notifications.value);
        }
        return;
      }

      _loadFromPrefs();
    } catch (_) {}
  }

  bool _loadFromPrefs() {
    final raw = _prefs?.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as List<dynamic>;
      notifications.value =
          decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      return true;
    }
    return false;
  }

  Future<void> _persistToLocal() async {
    if (LocalDatabase.instance.isReady) {
      try {
        await LocalDatabase.instance.replaceNotifications(notifications.value);
        return;
      } catch (_) {}
    }

    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setString(_storageKey, jsonEncode(notifications.value));
    } catch (_) {}
  }

  void resetSession({bool clearStorage = true}) {
    notifications.value = _defaultNotifications();
    if (clearStorage) {
      unawaited(clearLocalStorage());
    }
  }

  Future<void> clearLocalStorage() async {
    try {
      if (LocalDatabase.instance.isReady) {
        await LocalDatabase.instance.clearNotifications();
        await LocalDatabase.instance.clearOwnerUserId();
      }
      final prefs = _prefs;
      if (prefs != null) {
        await prefs.remove(_storageKey);
        await prefs.remove(_ownerKey);
      }
    } catch (_) {}
  }

  void addNotification({
    required String title,
    required String message,
    required String type,
    String time = 'Baru saja',
  }) {
    notifications.value = [
      {
        'title': title,
        'message': message,
        'time': time,
        'type': type,
        'isUnread': true,
      },
      ...notifications.value,
    ];
    unawaited(_persistToLocal());
  }

  void notifyProposalSubmitted(ProposalModel proposal) {
    final sponsor = proposal.sponsorName ?? 'sponsor mitra';
    final event = proposal.eventName ?? 'event Anda';
    const title = 'Proposal Terkirim';
    final message =
        'Proposal untuk "$event" berhasil dikirim ke $sponsor (Status: Pending).';
    addNotification(
      title: title,
      message: message,
      type: 'submitted',
    );
    unawaited(
      NotificationService.instance.showSystemPopup(
        title: title,
        body: message,
        data: {'type': 'proposal_detail', 'proposalId': proposal.id},
      ),
    );
  }

  void notifyProposalStatusChanged(ProposalModel proposal) {
    final sponsor = proposal.sponsorName ?? 'Sponsor mitra';
    final event = proposal.eventName ?? 'event Anda';
    final isAccepted = proposal.status == AppConstants.statusProposalAccepted;
    final title = isAccepted ? 'Proposal Diterima!' : 'Proposal Ditolak';
    final message = isAccepted
        ? '$sponsor menyetujui proposal untuk event "$event".'
        : '$sponsor belum dapat mendukung proposal untuk event "$event".';
    addNotification(
      title: title,
      message: message,
      type: isAccepted ? 'accepted' : 'rejected',
    );
    unawaited(
      NotificationService.instance.showSystemPopup(
        title: title,
        body: message,
        data: {'type': 'proposal_detail', 'proposalId': proposal.id},
      ),
    );
  }
}
