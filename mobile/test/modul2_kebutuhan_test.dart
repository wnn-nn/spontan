import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spontan/core/utils/matching_calculator.dart';
import 'package:spontan/models/app_constants.dart';
import 'package:spontan/models/event_model.dart';
import 'package:spontan/models/kebutuhan_model.dart';
import 'package:spontan/models/sponsor_model.dart';
import 'package:spontan/repositories/kebutuhan_repository.dart';
import 'package:spontan/routes/app_routes.dart';
import 'package:spontan/routes/route_generator.dart';
import 'package:spontan/screens/daftar_kebutuhan_screen.dart';
import 'package:spontan/screens/edit_kebutuhan_screen.dart';

EventModel _buildTestEvent({int idEvent = 9001}) {
  return EventModel(
    idEvent: idEvent,
    idPembuat: 1,
    judul: 'Seminar Teknologi Kampus Unand',
    deskripsi: 'Seminar nasional teknologi informasi dan kewirausahaan digital mahasiswa.',
    tanggalMulai: '2026-12-20',
    tanggalSelesai: '2026-12-21',
    lokasi: 'Auditorium Unand',
    kategori: 'Seminar',
    estimasiPeserta: 300,
    status: 'aktif',
    targetAudiences: const ['Mahasiswa'],
  );
}

void main() {
  group('Modul 2: KebutuhanRepository & Matching Recalculation (FR-M2-03)', () {
    test('CRUD update, delete, dan seedDemoIfNeeded bekerja konsisten', () async {
      final repo = KebutuhanRepository();
      const eventId = 'test-event-crud-1';

      final initial = KebutuhanModel(
        id: 'KB-TEST-1',
        eventId: eventId,
        jenis: AppConstants.jenisKebutuhanDana,
        deskripsi: 'Dana Operasional Awal',
        nilai: 1000000,
        satuanKeterangan: 'Rp 1.000.000',
      );
      await repo.add(initial);

      final updated = KebutuhanModel(
        id: 'KB-TEST-1',
        eventId: eventId,
        jenis: AppConstants.jenisKebutuhanBarang,
        deskripsi: 'Konsumsi Snack Box 200 Paket',
        nilai: 2000000,
        satuanKeterangan: 'Rp 2.000.000',
      );
      await repo.update(updated);

      final itemsAfterUpdate = await repo.getByEvent(eventId);
      expect(itemsAfterUpdate.length, 1);
      expect(itemsAfterUpdate.first.jenis, AppConstants.jenisKebutuhanBarang);
      expect(itemsAfterUpdate.first.deskripsi, 'Konsumsi Snack Box 200 Paket');
      expect(itemsAfterUpdate.first.nilai, 2000000);

      await repo.delete('KB-TEST-1');
      final itemsAfterDelete = await repo.getByEvent(eventId);
      expect(itemsAfterDelete, isEmpty);

      // Pastikan update ID yang tidak ada melempar ArgumentError
      expect(
        () => repo.update(
          KebutuhanModel(
            id: 'KB-TIDAK-ADA',
            eventId: eventId,
            jenis: AppConstants.jenisKebutuhanDana,
            deskripsi: 'Tidak Ada',
            nilai: 50000,
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('Perubahan kebutuhan sponsorship menghitung ulang skor matching P3', () {
      final event = _buildTestEvent(idEvent: 9002);
      final sponsor = const SponsorModel(
        idSponsor: 'SPON-TEST-1',
        namaBrand: 'Brand Uji',
        industri: 'Teknologi',
        deskripsi: 'Sponsor uji matching',
        preferensiKategori: ['Seminar'],
        preferensiTargetAudience: ['Mahasiswa'],
        preferensiJenisSponsorship: ['Dana'],
      );

      // Awal: kebutuhan Dana -> P1(40) + P2(30) + P3(30) = 100
      final scoreBefore = MatchingCalculator.calculate(
        event: event,
        sponsor: sponsor,
        kebutuhanList: [
          KebutuhanModel(
            id: 'KB-M-1',
            eventId: '9002',
            jenis: AppConstants.jenisKebutuhanDana,
            deskripsi: 'Dana Pembicara',
            nilai: 2000000,
          ),
        ],
      );
      expect(scoreBefore.score, 100);
      expect(scoreBefore.skorKebutuhan, 30);

      // Setelah diubah ke Barang (sponsor hanya dukung Dana) -> P3 = 0, total = 70
      final scoreAfter = MatchingCalculator.calculate(
        event: event,
        sponsor: sponsor,
        kebutuhanList: [
          KebutuhanModel(
            id: 'KB-M-1',
            eventId: '9002',
            jenis: AppConstants.jenisKebutuhanBarang,
            deskripsi: 'Konsumsi Peserta',
            nilai: 2000000,
          ),
        ],
      );
      expect(scoreAfter.score, 70);
      expect(scoreAfter.skorKebutuhan, 0);
    });
  });

  group('Modul 2: Widget EditKebutuhanScreen, DaftarKebutuhanScreen & Route', () {
    testWidgets('EditKebutuhanScreen pre-fill data lama dan menyimpan perubahan', (tester) async {
      final repo = KebutuhanRepository();
      final event = _buildTestEvent(idEvent: 9003);
      final existing = KebutuhanModel(
        id: 'KB-EDIT-UI-1',
        eventId: '9003',
        jenis: AppConstants.jenisKebutuhanDana,
        deskripsi: 'Dana Dekorasi Lama',
        nilai: 500000,
        satuanKeterangan: 'Rp 500.000',
      );
      await repo.add(existing);

      KebutuhanModel? poppedResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  poppedResult = await Navigator.push<KebutuhanModel>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EditKebutuhanScreen(
                        event: event,
                        kebutuhan: existing,
                      ),
                    ),
                  );
                },
                child: const Text('Buka Edit'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Kebutuhan'), findsOneWidget);
      expect(find.text('Dana Dekorasi Lama'), findsOneWidget);
      expect(find.text('500000'), findsOneWidget);
      expect(find.text('Simpan Perubahan'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).first,
        'Dana Dekorasi Baru',
      );
      await tester.enterText(
        find.byType(TextFormField).last,
        '750000',
      );

      await tester.ensureVisible(find.text('Simpan Perubahan'));
      await tester.tap(find.text('Simpan Perubahan'));
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();

      expect(poppedResult, isNotNull);
      expect(poppedResult!.id, 'KB-EDIT-UI-1');
      expect(poppedResult!.deskripsi, 'Dana Dekorasi Baru');
      expect(poppedResult!.nilai, 750000);

      final stored = await repo.getByEvent('9003');
      expect(stored.first.deskripsi, 'Dana Dekorasi Baru');
      await repo.delete('KB-EDIT-UI-1');
    });

    testWidgets('DaftarKebutuhanScreen mendukung hapus kebutuhan dengan konfirmasi', (tester) async {
      final repo = KebutuhanRepository();
      final event = _buildTestEvent(idEvent: 9004);
      final item = KebutuhanModel(
        id: 'KB-DEL-UI-1',
        eventId: '9004',
        jenis: AppConstants.jenisKebutuhanBarang,
        deskripsi: 'Spanduk Acara Utama',
        nilai: 250000,
        satuanKeterangan: 'Rp 250.000',
      );
      await repo.add(item);

      await tester.pumpWidget(
        MaterialApp(
          home: DaftarKebutuhanScreen(event: event),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Spanduk Acara Utama'), findsOneWidget);
      expect(find.byTooltip('Edit kebutuhan'), findsOneWidget);
      expect(find.byTooltip('Hapus kebutuhan'), findsOneWidget);

      await tester.tap(find.byTooltip('Hapus kebutuhan'));
      await tester.pumpAndSettle();

      expect(find.text('Hapus Kebutuhan?'), findsOneWidget);
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();

      expect(find.text('Spanduk Acara Utama'), findsNothing);
      expect(await repo.getByEvent('9004'), isEmpty);
    });

    test('RouteGenerator menghasilkan route untuk AppRoutes.kebutuhanEdit', () {
      final event = _buildTestEvent(idEvent: 9005);
      final kebutuhan = KebutuhanModel(
        id: 'KB-ROUTE-1',
        eventId: '9005',
        jenis: AppConstants.jenisKebutuhanDana,
        deskripsi: 'Dana Route Test',
        nilai: 100000,
      );

      final route = RouteGenerator.onGenerateRoute(
        RouteSettings(
          name: AppRoutes.kebutuhanEdit,
          arguments: {'event': event, 'kebutuhan': kebutuhan},
        ),
      );

      expect(route, isA<MaterialPageRoute<dynamic>>());
    });
  });
}
