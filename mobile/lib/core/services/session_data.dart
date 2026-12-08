import '../../repositories/kebutuhan_repository.dart';
import '../../repositories/notification_repository.dart';
import '../../repositories/proposal_repository.dart';
import '../../repositories/sponsor_repository.dart';
import 'auth_storage.dart';

class SessionData {
  static void reset({bool clearStorage = true}) {
    KebutuhanRepository().resetSession(clearStorage: clearStorage);
    NotificationRepository.instance.resetSession(clearStorage: clearStorage);
    ProposalRepository.instance.resetSession(clearStorage: clearStorage);
    SponsorRepository.instance.resetSession();
  }

  /// Menyiapkan state repository saat memasuki [MainNavigationScreen].
  /// Mempertahankan cache lokal (kebutuhan, proposal, notifikasi) selama akun yang aktif sama,
  /// dan me-reset state jika akun berganti atau berjalan di lingkungan test tanpa local storage.
  static Future<void> prepareForNavigation() async {
    final hasLocalStorage =
        NotificationRepository.instance.hasLocalStorage &&
        ProposalRepository.instance.hasLocalStorage &&
        KebutuhanRepository().hasLocalStorage;

    if (!hasLocalStorage) {
      reset(clearStorage: false);
      return;
    }

    final user = await AuthStorage.getUser();
    final currentUserId = user?.idUser.toString();
    final storedOwnerId =
        await NotificationRepository.instance.getStoredOwnerIdAsync();

    if (currentUserId != null &&
        storedOwnerId != null &&
        storedOwnerId.isNotEmpty &&
        storedOwnerId != currentUserId) {
      reset(clearStorage: false);
      await Future.wait([
        KebutuhanRepository().clearLocalStorage(),
        ProposalRepository.instance.clearLocalStorage(),
        NotificationRepository.instance.clearLocalStorage(),
      ]);
    }

    if (currentUserId != null && currentUserId.isNotEmpty) {
      await NotificationRepository.instance.saveOwnerId(currentUserId);
    }
  }

  static Future<void> signOut() async {
    reset(clearStorage: false);
    await Future.wait([
      KebutuhanRepository().clearLocalStorage(),
      ProposalRepository.instance.clearLocalStorage(),
      NotificationRepository.instance.clearLocalStorage(),
      AuthStorage.clear(),
    ]);
  }
}
