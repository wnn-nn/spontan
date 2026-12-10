import 'dart:convert';
import 'dart:typed_data';

/// Clock uji deterministik untuk pengujian unit & widget Modul 1 (Phase 1 — Task P1.3).
/// Selaras dengan `backend/src/scripts/modul1TestFixtures.js`.
class Modul1TestClock {
  final DateTime today;

  Modul1TestClock([String isoDate = '2026-12-09'])
    : today = _parseCalendarDate(isoDate);

  static DateTime _parseCalendarDate(String isoDate) {
    final parts = isoDate.split('-');
    if (parts.length != 3) {
      throw ArgumentError('Format tanggal clock harus YYYY-MM-DD: $isoDate');
    }
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  DateTime offsetDate(int days) =>
      DateTime(today.year, today.month, today.day + days);

  String get todayIso => formatIso(today);

  String offsetIso(int days) => formatIso(offsetDate(days));

  static String formatIso(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }
}

/// Pasangan akun uji A (pemilik utama) dan B (isolasi lintas akun).
class Modul1TestAccounts {
  static const Map<String, Object> accountA = {
    'id_user': 1,
    'nama': 'Anggun Uji A',
    'email': 'anggun.uji.a@student.unand.ac.id',
  };

  static const Map<String, Object> accountB = {
    'id_user': 2,
    'nama': 'Wanda Uji B',
    'email': 'wanda.uji.b@student.unand.ac.id',
  };
}

/// Fixture dasar Event JSON yang selalu valid terhadap `clock`, untuk pola mutasi satu field.
Map<String, Object?> createValidEventJson(
  Modul1TestClock clock, {
  Map<String, Object?> overrides = const {},
}) {
  return {
    'id_event': 101,
    'id_pembuat': 1,
    'judul': 'Seminar Nasional AI & Cloud 2026',
    'deskripsi':
        'Seminar edukasi teknologi terkini untuk mahasiswa dan umum di Auditorium Unand.',
    'tanggal_mulai': clock.offsetIso(10),
    'tanggal_selesai': clock.offsetIso(11),
    'lokasi': 'Auditorium Universitas Andalas',
    'kategori': 'Seminar',
    'estimasi_peserta': 250,
    'poster_event':
        'https://images.unsplash.com/photo-1540575467063-178a50c2df87',
    'status': 'draft',
    'target_audiences': ['Mahasiswa', 'Masyarakat Umum'],
    'created_at': '${clock.todayIso}T08:00:00.000Z',
    ...overrides,
  };
}

/// PNG 1x1 piksel sintetis valid (selaras dengan backend `createSyntheticPngBuffer`).
Uint8List createSyntheticPngBytes() => base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC'
  'AAAAC0lEQVR42mP8/x8AAwMCAO+jRHYAAAAASUVORK5CYII=',
);

/// PDF minimal 1 halaman sintetis valid (`%PDF-1.4`) sinkron dengan Modul 2.
Uint8List createSyntheticPdfBytes([String label = 'Proposal Uji SPONTAN']) {
  final doc =
      '%PDF-1.4\n'
      '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n'
      '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n'
      '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] >> endobj\n'
      '% $label\n'
      '%%EOF\n';
  return Uint8List.fromList(ascii.encode(doc));
}
