import '../../repositories/kebutuhan_repository.dart';
import '../../repositories/proposal_repository.dart';
import '../../repositories/sponsor_repository.dart';
import 'auth_storage.dart';

class SessionData {
  static void reset() {
    KebutuhanRepository().resetSession();
    ProposalRepository.instance.resetSession();
    SponsorRepository.instance.resetSession();
  }

  static Future<void> signOut() async {
    reset();
    await AuthStorage.clear();
  }
}
