import 'dart:async';

import '../../repositories/kebutuhan_repository.dart';
import '../../repositories/notification_repository.dart';
import '../../repositories/proposal_repository.dart';
import '../../repositories/sponsor_repository.dart';
import '../../services/notification_service.dart';
import 'auth_storage.dart';
import 'event_cache_scope.dart';

typedef SessionSignOutCallback = FutureOr<void> Function();

/// Mengoordinasikan siklus hidup sesi, isolasi cache antar akun, dan logout
/// secara serial (antrean tunggal) agar tidak terjadi balapan state (Task P2.3).
///
/// Catatan Kontrak Logout:
/// [signOut] mengakhiri sesi secara penuh di perangkat (menghapus token terenkripsi
/// Android Keystore / SharedPreferences, profil aktif, cache SQLite/SharedPreferences
/// lintas modul, antrean navigasi notifikasi, serta mengeksekusi callback pembersihan).
/// Pencabutan JWT stateless di sisi server sebelum `exp` belum diaktifkan kecuali
/// ditetapkan pada keputusan kontrak tim.
class SessionData {
  static Future<void>? _serialQueue;
  static final List<SessionSignOutCallback> _signOutCallbacks = [];

  /// Mendaftarkan callback pembersihan tambahan saat logout/ganti akun
  /// (dipakai Fase 4 untuk membatalkan pengingat H-7 & menahan tap akun lama).
  static void registerSignOutCallback(SessionSignOutCallback callback) {
    if (!_signOutCallbacks.contains(callback)) {
      _signOutCallbacks.add(callback);
    }
  }

  static void unregisterSignOutCallback(SessionSignOutCallback callback) {
    _signOutCallbacks.remove(callback);
  }

  static Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    late final Future<void> queued;
    queued = (_serialQueue ?? Future<void>.value()).then((_) async {
      try {
        final value = await action();
        if (identical(_serialQueue, queued)) _serialQueue = null;
        completer.complete(value);
      } catch (e, st) {
        if (identical(_serialQueue, queued)) _serialQueue = null;
        completer.completeError(e, st);
      }
    });
    // Release an idle tail before resolving the caller. A completed Future can
    // otherwise retain a finished widget/isolate Zone across session starts.
    _serialQueue = queued;
    return completer.future;
  }

  static void reset({bool clearStorage = true}) {
    EventCacheScope.reset();
    KebutuhanRepository().resetSession(clearStorage: clearStorage);
    NotificationRepository.instance.resetSession(clearStorage: clearStorage);
    ProposalRepository.instance.resetSession(clearStorage: clearStorage);
    SponsorRepository.instance.resetSession();
  }

  static Future<void> _runSignOutCallbacks({String? previousAuthToken}) async {
    await NotificationService.instance.clearPendingSessionState(
      previousAuthToken: previousAuthToken,
    );
    final snapshot = List<SessionSignOutCallback>.from(_signOutCallbacks);
    for (final cb in snapshot) {
      try {
        await cb();
      } catch (_) {}
    }
  }

  /// Menyiapkan state seluruh repository secara serial SEBELUM shell navigasi
  /// atau callback notifikasi menampilkan data akun.
  static Future<void> prepareForNavigation() {
    return _enqueue(() async {
      await AuthStorage.getToken();
      final user = await AuthStorage.getUser();
      final currentUserId = user?.idUser != null && user!.idUser > 0
          ? user.idUser.toString()
          : null;

      final hasLocalStorage =
          NotificationRepository.instance.hasLocalStorage &&
          ProposalRepository.instance.hasLocalStorage &&
          KebutuhanRepository().hasLocalStorage;

      if (!hasLocalStorage) {
        reset(clearStorage: false);
        SponsorRepository.instance.setActiveUser(currentUserId);
        NotificationRepository.instance.bindOwner(currentUserId);
        NotificationService.instance.bindVerifiedSession(currentUserId);
        return;
      }

      final storedOwnerId = await NotificationRepository.instance
          .getStoredOwnerIdAsync();

      if (currentUserId != null &&
          storedOwnerId != null &&
          storedOwnerId.isNotEmpty &&
          storedOwnerId != currentUserId) {
        await _runSignOutCallbacks();
        reset(clearStorage: false);
        await Future.wait([
          KebutuhanRepository().clearLocalStorage(),
          ProposalRepository.instance.clearLocalStorage(),
          NotificationRepository.instance.clearLocalStorage(),
        ]);
      } else if (currentUserId != null) {
        // Pastikan proposal seed demo bawaan tidak bocor sebagai angka dummy akun nyata
        ProposalRepository.instance.clearUnownedDemoProposals();
      }

      SponsorRepository.instance.setActiveUser(currentUserId);
      NotificationRepository.instance.bindOwner(currentUserId);
      NotificationService.instance.bindVerifiedSession(currentUserId);

      if (currentUserId != null && currentUserId.isNotEmpty) {
        await NotificationRepository.instance.saveOwnerId(currentUserId);
      }
    });
  }

  /// Mengakhiri sesi pengguna aktif di perangkat melalui satu jalur serial yang ditunggu.
  static Future<void> signOut() {
    final previousAuthToken = AuthStorage.cachedToken;
    AuthStorage.invalidateSession();
    return _enqueue(() async {
      await _runSignOutCallbacks(previousAuthToken: previousAuthToken);
      reset(clearStorage: false);
      await Future.wait([
        KebutuhanRepository().clearLocalStorage(),
        ProposalRepository.instance.clearLocalStorage(),
        NotificationRepository.instance.clearLocalStorage(),
        AuthStorage.clear(),
      ]);
    });
  }
}
