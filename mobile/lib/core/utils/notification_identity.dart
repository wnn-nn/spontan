/// Stable across process starts (String.hashCode has no such guarantee).
int notificationDeviceId(String value) {
  var hash = 0x811c9dc5;
  for (final code in value.codeUnits) {
    hash = ((hash ^ code) * 0x01000193) & 0x7fffffff;
  }
  // Lower namespace for immediate event/proposal popups. Reminder alarms use
  // bit 30, so showing a proposal can never replace a scheduled event alarm.
  final id = hash & 0x3fffffff;
  return id == 0 ? 1 : id;
}
