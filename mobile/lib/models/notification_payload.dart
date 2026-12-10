/// Only entity IDs and version keys travel through system notification payloads.
/// Display text is read from the account's verified REST snapshot.
class NotificationPayload {
  final String type;
  final String? ownerId;
  final String? eventId;
  final String? proposalId;
  final String? businessKey;

  const NotificationPayload({
    required this.type,
    this.ownerId,
    this.eventId,
    this.proposalId,
    this.businessKey,
  });

  bool get isEvent => type == 'event_detail';
  bool get isSponsorMatching => type == 'sponsor_matching';

  static NotificationPayload? parse(Map<String, dynamic> data) {
    if (data['v'] != null && ![1, 2, '1', '2'].contains(data['v'])) return null;
    final rawType = data['type']?.toString();
    final eventId = (data['eventId'] ?? data['event_id'])?.toString();
    final proposalId = (data['proposalId'] ?? data['proposal_id'])?.toString();
    final owner = (data['ownerId'] ?? data['owner_user_id'])?.toString();
    final key = (data['businessKey'] ?? data['business_key'])?.toString();
    if (key != null && key.length > 255) return null;
    if (['event_detail', 'deadline_event', 'event_status'].contains(rawType)) {
      if (!_positiveId(eventId) || !_positiveId(owner)) return null;
      return NotificationPayload(
        type: 'event_detail',
        ownerId: owner,
        eventId: eventId,
        businessKey: key,
      );
    }
    if (['sponsor_matching', 'matching'].contains(rawType)) {
      if (owner != null && owner.isNotEmpty && !_positiveId(owner)) {
        return null;
      }
      if (eventId != null && eventId.isNotEmpty && !_positiveId(eventId)) {
        return null;
      }
      return NotificationPayload(
        type: 'sponsor_matching',
        ownerId: owner,
        eventId: eventId,
        businessKey: key,
      );
    }
    if (['proposal_detail', 'proposal_status'].contains(rawType) ||
        (rawType == null && proposalId != null)) {
      if (proposalId == null || proposalId.isEmpty || proposalId.length > 100) {
        return null;
      }
      return NotificationPayload(
        type: 'proposal_detail',
        ownerId: owner,
        proposalId: proposalId,
        businessKey: key,
      );
    }
    return null;
  }

  static bool _positiveId(String? value) =>
      value != null &&
      RegExp(r'^[1-9]\d*$').hasMatch(value) &&
      int.tryParse(value) != null;

  Map<String, dynamic> toJson() => {
    'v': 2,
    'type': type,
    'ownerId': ?ownerId,
    'eventId': ?eventId,
    'proposalId': ?proposalId,
    'businessKey': ?businessKey,
  };
}
