import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/constants/app_colors.dart';
import '../repositories/notification_repository.dart';
import '../services/notification_service.dart';

class NotificationScreen extends StatelessWidget {
  const NotificationScreen({super.key});

  static String formatNotificationTime(
    Map<String, dynamic> notif, {
    DateTime? now,
  }) {
    final occurredRaw = notif['occurred_at']?.toString();
    final parsed = occurredRaw != null ? DateTime.tryParse(occurredRaw) : null;
    if (parsed == null) {
      return notif['time']?.toString() ?? 'Baru saja';
    }
    final local = parsed.toLocal();
    final ref = (now ?? DateTime.now()).toLocal();
    final diff = ref.difference(local);
    if (diff.isNegative || diff.inMinutes < 1) return 'Baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} menit lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    if (diff.inDays < 7) return '${diff.inDays} hari lalu';
    return DateFormat('dd MMM, HH:mm').format(local);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Notifikasi',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Tandai semua dibaca',
            icon: const Icon(Icons.done_all),
            onPressed: () async {
              await NotificationRepository.instance.markAllRead();
            },
          ),
          IconButton(
            tooltip: 'Izin notifikasi',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () async {
              await NotificationService.instance
                  .requestOrOpenNotificationSettings();
            },
          ),
          IconButton(
            tooltip: 'Status Perangkat FCM',
            icon: const Icon(
              Icons.phonelink_setup_rounded,
              color: AppColors.textPrimary,
            ),
            onPressed: () => _showFcmStatusSheet(context),
          ),
        ],
      ),
      body: ValueListenableBuilder<List<Map<String, dynamic>>>(
        valueListenable: NotificationRepository.instance.notifications,
        builder: (context, notifications, _) => Column(
          children: [
            ValueListenableBuilder<NotificationDeviceStatus?>(
              valueListenable: NotificationService.instance.deviceStatus,
              builder: (context, devStatus, _) =>
                  ValueListenableBuilder<AuthorizationStatus?>(
                    valueListenable:
                        NotificationService.instance.authorizationStatus,
                    builder: (context, authStatus, _) {
                      final isDenied = devStatus != null
                          ? !devStatus.appEnabled
                          : (authStatus == AuthorizationStatus.denied ||
                                authStatus ==
                                    AuthorizationStatus.deniedPermanently);
                      final isChannelRestricted =
                          devStatus != null && devStatus.isChannelRestricted;
                      if (!isDenied && !isChannelRestricted) {
                        return const SizedBox.shrink();
                      }
                      final title = isDenied
                          ? 'Notifikasi perangkat belum aktif'
                          : 'Pop-up notifikasi dibatasi perangkat';
                      final subtitle = isDenied
                          ? 'Aktifkan notifikasi agar kamu tidak melewatkan informasi terbaru mengenai event, proposal, dan sponsorship.'
                          : 'Aktifkan pop-up mengambang pada saluran Notifikasi SPONTAN di Setelan Android agar notifikasi muncul di bagian atas layar.';
                      final buttonLabel = isDenied
                          ? 'Aktifkan Notifikasi'
                          : 'Buka Setelan Notifikasi';
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Container(
                          key: const ValueKey('notification-permission-banner'),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFFDE68A),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.notifications_off_outlined,
                                    color: Color(0xFFB45309),
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      title,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF92400E),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF78350F),
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  key: const ValueKey(
                                    'notification-enable-button',
                                  ),
                                  onPressed: () async {
                                    await NotificationService.instance
                                        .requestOrOpenNotificationSettings();
                                  },
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.notifications_active_outlined,
                                    size: 18,
                                  ),
                                  label: Text(buttonLabel),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: NotificationRepository.instance.persistenceError,
              builder: (_, error, _) =>
                  error == null ? const SizedBox.shrink() : Text(error),
            ),
            if (notifications.isEmpty)
              const Expanded(
                child: Center(child: Text('Belum ada notifikasi.')),
              )
            else
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: notifications.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final notif = notifications[index];
                    final isUnread = notif['isUnread'] as bool? ?? false;
                    final type = notif['type'] as String? ?? 'matching';
                    final isEventUnavailable =
                        notif['event_unavailable'] == true;

                    IconData icon;
                    Color iconColor;
                    Color iconBg;

                    if (type == 'accepted') {
                      icon = Icons.check_circle_rounded;
                      iconColor = const Color(0xFF059669);
                      iconBg = const Color(0xFFD1FAE5);
                    } else if (type == 'rejected') {
                      icon = Icons.cancel_rounded;
                      iconColor = const Color(0xFFDC2626);
                      iconBg = const Color(0xFFFEE2E2);
                    } else if (type == 'submitted') {
                      icon = Icons.send_rounded;
                      iconColor = AppColors.primary;
                      iconBg = AppColors.primaryLight;
                    } else if (type == 'reminder' || type == 'deadline_event') {
                      icon = Icons.access_time_filled_rounded;
                      iconColor = const Color(0xFFD97706);
                      iconBg = const Color(0xFFFEF3C7);
                    } else {
                      icon = Icons.auto_awesome_rounded;
                      iconColor = AppColors.primary;
                      iconBg = AppColors.primaryLight;
                    }

                    return GestureDetector(
                      key: ValueKey('notification-${notif['id']}'),
                      onTap: () async {
                        await NotificationRepository.instance.markRead(
                          notif['id'].toString(),
                        );
                        if (isEventUnavailable) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Event terkait sudah tidak tersedia.',
                                ),
                              ),
                            );
                          }
                          return;
                        }
                        final payload = notif['payload'];
                        if (payload is Map) {
                          await NotificationService.instance
                              .handleDataNavigation(
                                Map<String, dynamic>.from(payload),
                              );
                        } else if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Notifikasi lama ini tidak memiliki tautan detail.',
                              ),
                            ),
                          );
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isUnread
                              ? AppColors.surface
                              : AppColors.surface.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isUnread
                                ? AppColors.primary.withValues(alpha: 0.3)
                                : AppColors.border,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isUnread ? 0.03 : 0.01,
                              ),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: iconBg,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(icon, color: iconColor, size: 20),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          notif['title'] as String,
                                          style: TextStyle(
                                            fontWeight: isUnread
                                                ? FontWeight.bold
                                                : FontWeight.w600,
                                            fontSize: 14,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        formatNotificationTime(notif),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    notif['message'] as String,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary,
                                      height: 1.35,
                                    ),
                                  ),
                                  if (isEventUnavailable) ...[
                                    const SizedBox(height: 6),
                                    Container(
                                      key: ValueKey(
                                        'notification-unavailable-${notif['id']}',
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceMuted,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: AppColors.border,
                                        ),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.event_busy_outlined,
                                            size: 13,
                                            color: AppColors.textMuted,
                                          ),
                                          SizedBox(width: 4),
                                          Text(
                                            'Event tidak tersedia',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showFcmStatusSheet(BuildContext context) {
    final service = NotificationService.instance;
    if (service.isSupportedPlatform &&
        (service.fcmToken.value == null || service.fcmToken.value!.isEmpty)) {
      unawaited(service.refreshFcmTokens());
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.notifications_active_rounded,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Status Perangkat FCM',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (!service.isSupportedPlatform)
                  const Text(
                    'Push notification FCM aktif di perangkat Android.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  )
                else ...[
                  ValueListenableBuilder<AuthorizationStatus?>(
                    valueListenable: service.authorizationStatus,
                    builder: (context, status, _) {
                      final label = switch (status) {
                        AuthorizationStatus.authorized => 'Diizinkan',
                        AuthorizationStatus.provisional => 'Provisional',
                        AuthorizationStatus.denied => 'Ditolak',
                        AuthorizationStatus.deniedPermanently =>
                          'Ditolak permanen',
                        AuthorizationStatus.notDetermined => 'Belum diminta',
                        null => 'Menunggu inisialisasi...',
                      };
                      return Text(
                        'Izin notifikasi: $label',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  _buildTokenSection(
                    context: context,
                    sheetContext: sheetContext,
                    label: 'FCM Registration Token (untuk Send test message):',
                    listenable: service.fcmToken,
                    emptyText: 'Mengambil FCM Token...',
                    copyLabel: 'Salin FCM Token',
                    copiedMessage: 'FCM Token berhasil disalin',
                  ),
                  ValueListenableBuilder<String?>(
                    valueListenable: service.installationId,
                    builder: (context, fid, _) {
                      if (fid == null || fid.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: _buildTokenSection(
                          context: context,
                          sheetContext: sheetContext,
                          label: 'Firebase Installation ID (FID):',
                          listenable: service.installationId,
                          emptyText: '',
                          copyLabel: 'Salin Installation ID',
                          copiedMessage: 'Installation ID berhasil disalin',
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(service.refreshFcmTokens()),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Muat Ulang Token FCM'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        await service.showLocalTestPopup();
                        if (!sheetContext.mounted) return;
                        Navigator.pop(sheetContext);
                      },
                      icon: const Icon(
                        Icons.notifications_active_rounded,
                        size: 18,
                      ),
                      label: const Text('Uji Pop-Up di HP Sekarang'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTokenSection({
    required BuildContext context,
    required BuildContext sheetContext,
    required String label,
    required ValueListenable<String?> listenable,
    required String emptyText,
    required String copyLabel,
    required String copiedMessage,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 4),
        ValueListenableBuilder<String?>(
          valueListenable: listenable,
          builder: (context, value, _) {
            if (value == null || value.isEmpty) {
              return ValueListenableBuilder<String?>(
                valueListenable: NotificationService.instance.fcmError,
                builder: (context, err, _) => Text(
                  err != null ? 'Gagal mengambil token FCM: $err' : emptyText,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: SelectableText(
                    value,
                    maxLines: 3,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: value));
                      if (!sheetContext.mounted) return;
                      Navigator.pop(sheetContext);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(copiedMessage)));
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: Text(copyLabel),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
