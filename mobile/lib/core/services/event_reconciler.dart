import '../../repositories/kebutuhan_repository.dart';
import '../../repositories/notification_repository.dart';
import '../../repositories/proposal_repository.dart';
import '../../repositories/sponsor_repository.dart';
import 'event_cache_scope.dart';
import 'auth_storage.dart';
import '../../services/notification_service.dart';

class EventReconciler {
  EventReconciler._();

  static Future<void> snapshot(Set<String> ids) async {
    final epoch = AuthStorage.sessionEpoch;
    EventCacheScope.snapshot(ids);
    SponsorRepository.instance.reconcileEvents();
    await KebutuhanRepository().reconcileEvents();
    if (epoch != AuthStorage.sessionEpoch) return;
    // Do not infer history retention from the active event list.
    await ProposalRepository.instance.refreshProposalStatuses();
  }

  static Future<void> deleted(int id, {String disposition = 'deleted'}) async {
    final epoch = AuthStorage.sessionEpoch;
    final eventId = id.toString();
    EventCacheScope.deleted(eventId);
    await NotificationService.instance.onEventDeleted(id);
    if (epoch != AuthStorage.sessionEpoch) return;
    SponsorRepository.instance.reconcileEvents();
    await KebutuhanRepository().reconcileEvents();
    if (epoch != AuthStorage.sessionEpoch) return;
    if (disposition == 'archived') {
      await ProposalRepository.instance.retainHistoricalOnEventArchive(eventId);
    } else {
      await ProposalRepository.instance.removeDeletedEvent(eventId);
    }
    if (epoch != AuthStorage.sessionEpoch) return;
    await NotificationRepository.instance.markEventUnavailable(eventId);
  }
}
