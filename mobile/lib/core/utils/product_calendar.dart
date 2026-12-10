/// Product dates use Asia/Jakarta (UTC+7), regardless of device timezone.
class ProductCalendar {
  ProductCalendar._();

  static DateTime today({DateTime? now}) {
    final jakarta = (now ?? DateTime.now()).toUtc().add(
      const Duration(hours: 7),
    );
    return DateTime(jakarta.year, jakarta.month, jakarta.day);
  }
}
