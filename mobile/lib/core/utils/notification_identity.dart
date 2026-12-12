int notificationDeviceId(String value) {
  var hash = 0x811c9dc5;
  for (final code in value.codeUnits) {
    hash = ((hash ^ code) * 0x01000193) & 0x7fffffff;
  }
  final id = hash & 0x3fffffff;
  return id == 0 ? 1 : id;
}
