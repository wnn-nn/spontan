import 'package:flutter/foundation.dart';

import '../models/app_constants.dart';
import '../models/proposal_model.dart';

/// Penyimpanan notifikasi in-memory untuk modul lintas fitur (FR-M2 & PRD §2.9).
class NotificationRepository {
  static final NotificationRepository _instance = NotificationRepository._internal();
  static NotificationRepository get instance => _instance;

  factory NotificationRepository() => _instance;

  NotificationRepository._internal() {
    notifications.value = _defaultNotifications();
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

  void resetSession() {
    notifications.value = _defaultNotifications();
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
  }

  void notifyProposalSubmitted(ProposalModel proposal) {
    final sponsor = proposal.sponsorName ?? 'sponsor mitra';
    final event = proposal.eventName ?? 'event Anda';
    addNotification(
      title: 'Proposal Terkirim',
      message: 'Proposal untuk "$event" berhasil dikirim ke $sponsor (Status: Pending).',
      type: 'submitted',
    );
  }

  void notifyProposalStatusChanged(ProposalModel proposal) {
    final sponsor = proposal.sponsorName ?? 'Sponsor mitra';
    final event = proposal.eventName ?? 'event Anda';
    final isAccepted = proposal.status == AppConstants.statusProposalAccepted;
    addNotification(
      title: isAccepted ? 'Proposal Diterima!' : 'Proposal Ditolak',
      message: isAccepted
          ? '$sponsor menyetujui proposal untuk event "$event".'
          : '$sponsor belum dapat mendukung proposal untuk event "$event".',
      type: isAccepted ? 'accepted' : 'rejected',
    );
  }
}
