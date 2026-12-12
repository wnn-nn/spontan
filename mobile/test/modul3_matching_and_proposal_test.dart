import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spontan/core/services/event_cache_scope.dart';
import 'package:spontan/core/utils/matching_calculator.dart';
import 'package:spontan/models/app_constants.dart';
import 'package:spontan/models/event_model.dart';
import 'package:spontan/models/kebutuhan_model.dart';
import 'package:spontan/models/proposal_model.dart';
import 'package:spontan/models/sponsor_model.dart';
import 'package:spontan/models/sponsor_tersimpan_model.dart';
import 'package:spontan/repositories/notification_repository.dart';
import 'package:spontan/repositories/proposal_repository.dart';
import 'package:spontan/repositories/sponsor_repository.dart';
import 'package:spontan/screens/saved_sponsors_screen.dart';

void main() {
  group('Modul 3: Matching Calculator Tests (PRD v1.1 §2.8 & FR-M3-02)', () {
    final sampleEvent = EventModel(
      idEvent: 1,
      idPembuat: 1,
      judul: 'Seminar Nasional Teknologi dan Karir 2026',
      deskripsi: 'Seminar teknologi nasional untuk membekali mahasiswa dan pelajar dengan skill masa depan.',
      tanggalMulai: '2026-11-20',
      tanggalSelesai: '2026-11-20',
      lokasi: 'Auditorium Universitas Andalas',
      kategori: 'Seminar',
      estimasiPeserta: 300,
      status: 'aktif',
      targetAudiences: const ['Mahasiswa', 'Pelajar (SMA/SMK)'],
    );

    final kebutuhanDana = KebutuhanModel(
      id: 'KEB-001',
      eventId: '1',
      jenis: AppConstants.jenisKebutuhanDana,
      deskripsi: 'Bantuan Dana Operasional',
      nilai: 5000000,
    );

    final kebutuhanBarang = KebutuhanModel(
      id: 'KEB-002',
      eventId: '1',
      jenis: AppConstants.jenisKebutuhanBarang,
      deskripsi: 'Snack Konsumsi Peserta',
      nilai: 3000000,
    );

    test('Hitung skor sempurna (100) bila P1, P2, dan P3 terpenuhi', () {
      const sponsorSempurna = SponsorModel(
        idSponsor: 'SPON-TEST-1',
        namaBrand: 'PT Maju Bersama',
        industri: 'Teknologi',
        deskripsi: 'Sponsor teknologi',
        preferensiKategori: ['Seminar'],
        preferensiTargetAudience: ['Mahasiswa'],
        preferensiJenisSponsorship: ['Dana', 'Barang'],
        kontakEmail: 'csr@maju.id',
      );

      final score = MatchingCalculator.calculate(
        event: sampleEvent,
        sponsor: sponsorSempurna,
        kebutuhanList: [kebutuhanDana, kebutuhanBarang],
      );

      expect(score.skorKategori, 40);
      expect(score.skorAudience, 30);
      expect(score.skorKebutuhan, 30);
      expect(score.score, 100);
      expect(score.label, 'Tinggi');
      expect(score.kriteriaTerpenuhiCount, 3);
    });

    test('Hitung skor parsial (70 = P1: 40 + P2: 30 + P3: 0)', () {
      const sponsorTanpaKebutuhanCocok = SponsorModel(
        idSponsor: 'SPON-TEST-2',
        namaBrand: 'Media Partner Express',
        industri: 'Media',
        deskripsi: 'Khusus media partner',
        preferensiKategori: ['Seminar'],
        preferensiTargetAudience: ['Mahasiswa'],
        preferensiJenisSponsorship: ['Media Partner'], // Tidak butuh Dana/Barang
        kontakEmail: 'redaksi@express.id',
      );

      final score = MatchingCalculator.calculate(
        event: sampleEvent,
        sponsor: sponsorTanpaKebutuhanCocok,
        kebutuhanList: [kebutuhanDana, kebutuhanBarang],
      );

      expect(score.skorKategori, 40);
      expect(score.skorAudience, 30);
      expect(score.skorKebutuhan, 0);
      expect(score.score, 70);
      expect(score.label, 'Sedang');
      expect(score.kriteriaTerpenuhiCount, 2);
    });

    test('Filter ambang batas: hanya sponsor dengan total skor >= 40 yang ditampilkan', () {
      const sponsorTidakCocokSamaSekali = SponsorModel(
        idSponsor: 'SPON-TEST-LOW',
        namaBrand: 'Sponsor Berbeda Jauh',
        industri: 'Konstruksi Berat',
        deskripsi: 'Hanya event lomba olahraga',
        preferensiKategori: ['Kompetisi'],
        preferensiTargetAudience: ['Masyarakat Umum'],
        preferensiJenisSponsorship: ['Jasa'],
        kontakEmail: 'info@low.id',
      );

      final recommendations = MatchingCalculator.calculateRecommendations(
        event: sampleEvent,
        allSponsors: [sponsorTidakCocokSamaSekali],
        kebutuhanList: [kebutuhanDana],
      );

      expect(recommendations.isEmpty, isTrue);
    });

    test('Sorting rekomendasi: skor tertinggi dahulu, jika skor sama urut abjad namaBrand', () {
      const sponsorA = SponsorModel(
        idSponsor: 'A',
        namaBrand: 'Brand Alpha',
        industri: 'IT',
        deskripsi: 'A',
        preferensiKategori: ['Seminar'],
        preferensiTargetAudience: ['Mahasiswa'],
        preferensiJenisSponsorship: ['Dana'],
        kontakEmail: 'a@a.id',
      );

      const sponsorB = SponsorModel(
        idSponsor: 'B',
        namaBrand: 'Brand Beta',
        industri: 'IT',
        deskripsi: 'B',
        preferensiKategori: ['Seminar'],
        preferensiTargetAudience: ['Mahasiswa'],
        preferensiJenisSponsorship: ['Dana'],
        kontakEmail: 'b@b.id',
      );

      final recommendations = MatchingCalculator.calculateRecommendations(
        event: sampleEvent,
        allSponsors: [sponsorB, sponsorA],
        kebutuhanList: [kebutuhanDana],
      );

      expect(recommendations.length, 2);
      expect(recommendations[0].sponsor?.namaBrand, 'Brand Alpha');
      expect(recommendations[1].sponsor?.namaBrand, 'Brand Beta');
    });
  });

  group('Modul 3: Sponsor Bookmark Tests (FR-M3-01)', () {
    final repo = SponsorRepository.instance;

    test('Toggle bookmark sponsor sasaran berfungsi dengan baik', () async {
      const eventId = 'TEST_EVT_100';
      const sponsorId = 'SPON-001';

      // Pastikan awalnya false
      final initialStatus = await repo.isSponsorSaved(eventId, sponsorId);
      expect(initialStatus, isFalse);

      // Bookmark pertama -> true
      final toggledOn = await repo.toggleSaveSponsor(eventId, sponsorId);
      expect(toggledOn, isTrue);
      expect(await repo.isSponsorSaved(eventId, sponsorId), isTrue);

      // Bookmark kedua -> false (un-bookmark)
      final toggledOff = await repo.toggleSaveSponsor(eventId, sponsorId);
      expect(toggledOff, isFalse);
      expect(await repo.isSponsorSaved(eventId, sponsorId), isFalse);
    });
  });

  group('Modul 3: Proposal Tracking & Pembatalan Tests (FR-M3-03 & FR-M3-04)', () {
    final repo = ProposalRepository.instance;

    test('Membatalkan proposal yang pending berhasil dan menyimpan alasan pembatalan', () async {
      final proposals = await repo.getAll();
      final pendingProposal = proposals.firstWhere(
        (p) => p.status == AppConstants.statusProposalPending,
      );

      const alasan = 'Perubahan jadwal kegiatan acara secara mendadak oleh pihak fakultas';
      final updated = await repo.cancelProposal(
        pendingProposal.id,
        alasan,
      );

      expect(updated.status, AppConstants.statusProposalCancelled);
      expect(updated.alasanPembatalan, alasan);
      expect(updated.statusDiperbaruiPada, isNotNull);

      // Verifikasi di repository juga berubah
      final retrieved = await repo.getById(pendingProposal.id);
      expect(retrieved?.status, AppConstants.statusProposalCancelled);
      expect(retrieved?.alasanPembatalan, alasan);
    });

    test('Membatalkan proposal dengan status selain pending harus melempar StateError', () async {
      final proposals = await repo.getAll();
      final acceptedProposal = proposals.firstWhere(
        (p) => p.status == AppConstants.statusProposalAccepted,
      );

      expect(
        () async => await repo.cancelProposal(
          acceptedProposal.id,
          'Mau batalkan proposal yang sudah di-accept',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('Membatalkan proposal dengan alasan kosong atau kurang dari 5 karakter melempar ArgumentError', () async {
      final newProposal = ProposalModel(
        id: 'PROP-TEST-VALIDATION',
        eventId: '99',
        sponsorId: 'SPON-002',
        isiProposal: 'Pesan pengantar uji validasi pembatalan',
        status: AppConstants.statusProposalPending,
      );
      await repo.add(newProposal);

      // Alasan hanya spasi -> setelah trim menjadi kosong
      await expectLater(
        () => repo.cancelProposal(newProposal.id, '   '),
        throwsA(isA<ArgumentError>()),
      );

      // Alasan 4 karakter (< 5)
      await expectLater(
        () => repo.cancelProposal(newProposal.id, 'bata'),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('Modul 3: Integrasi Bookmark Remote & Isolasi Akun', () {
    test('CRUD bookmark remote, isolasi akun, dan event tidak tersedia', () async {
      final repo = SponsorRepository.instance;
      repo.resetSession();
      EventCacheScope.snapshot(const {'10'});

      final remoteStore = <SponsorTersimpanModel>[];
      repo.remoteBookmarkCreator = (eventId, sponsorId, catatan) async {
        final item = SponsorTersimpanModel(
          id: '42',
          idUser: repo.activeUserId ?? '1',
          idEvent: eventId,
          idSponsor: sponsorId,
          catatan: catatan,
          createdAt: DateTime(2026, 12, 10),
        );
        remoteStore.add(item);
        return item;
      };
      repo.remoteBookmarkNoteUpdater = (id, catatan) async {
        final idx = remoteStore.indexWhere((b) => b.id == id);
        final updated = remoteStore[idx].copyWith(catatan: catatan);
        remoteStore[idx] = updated;
        return updated;
      };
      repo.remoteBookmarkDeleter = (id) async {
        remoteStore.removeWhere((b) => b.id == id);
      };

      try {
        repo.setActiveUser('1');
        expect(await repo.toggleSaveSponsor('10', 'SPON-001'), isTrue);
        expect(repo.currentSavedCount, 1);

        await repo.updateSponsorNote('10', 'SPON-001', 'Hubungi PIC Humas');
        expect(await repo.getSponsorNote('10', 'SPON-001'), 'Hubungi PIC Humas');

        // Pindah akun -> bookmark akun 1 tidak bocor ke akun 2
        repo.setActiveUser('2');
        expect(repo.currentSavedCount, 0);
        expect(await repo.isSponsorSaved('10', 'SPON-001'), isFalse);

        // Kembali ke akun 1 -> hapus bookmark memanggil remote deleter
        repo.setActiveUser('1');
        expect(await repo.toggleSaveSponsor('10', 'SPON-001'), isFalse);
        expect(remoteStore, isEmpty);

        // Event tidak tersedia -> tolak mutasi bookmark
        await expectLater(
          () => repo.toggleSaveSponsor('999', 'SPON-001'),
          throwsA(isA<StateError>()),
        );
      } finally {
        repo.remoteBookmarkCreator = null;
        repo.remoteBookmarkNoteUpdater = null;
        repo.remoteBookmarkDeleter = null;
        repo.resetSession();
        EventCacheScope.reset();
      }
    });

    test('Notifikasi sponsor_matching dan Cancelled tercatat dengan deduplikasi', () {
      final notifRepo = NotificationRepository.instance;
      notifRepo.resetSession(clearStorage: false);
      notifRepo.bindOwner('1');

      notifRepo.notifySponsorMatching(
        eventId: '10',
        eventTitle: 'Seminar AI 2026',
        matchCount: 3,
        topScore: 100,
        topSponsorName: 'PT Telkom Indonesia',
      );
      // Pemanggilan ulang dengan parameter sama tidak menggandakan notifikasi
      notifRepo.notifySponsorMatching(
        eventId: '10',
        eventTitle: 'Seminar AI 2026',
        matchCount: 3,
        topScore: 100,
        topSponsorName: 'PT Telkom Indonesia',
      );

      final matchingNotifs = notifRepo.notifications.value
          .where((n) => n['type'] == 'matching')
          .toList();
      expect(matchingNotifs.length, 1);
      expect(matchingNotifs.first['title'], 'Rekomendasi Sponsor Cocok!');
      expect(
        matchingNotifs.first['message'].toString(),
        contains('PT Telkom Indonesia'),
      );

      notifRepo.notifyProposalStatusChanged(
        ProposalModel(
          id: '99',
          eventId: '10',
          sponsorId: 'SPON-001',
          sponsorName: 'PT Telkom Indonesia',
          eventName: 'Seminar AI 2026',
          isiProposal: 'Pengajuan sponsorship',
          status: AppConstants.statusProposalCancelled,
          alasanPembatalan: 'Sudah dapat sponsor lain',
        ),
      );
      final cancelledNotifs = notifRepo.notifications.value
          .where((n) => n['type'] == 'cancelled')
          .toList();
      expect(cancelledNotifs.length, 1);
      expect(
        cancelledNotifs.first['message'].toString(),
        contains('Sudah dapat sponsor lain'),
      );

      notifRepo.resetSession(clearStorage: false);
    });

    testWidgets(
      'SavedSponsorsScreen memanggil refreshSavedSponsors saat dibuka dan menyediakan tombol Muat Ulang saat kosong',
      (tester) async {
        final repo = SponsorRepository.instance;
        var fetchCount = 0;
        var returnItems = false;

        addTearDown(() {
          repo.remoteBookmarkFetcher = null;
          repo.resetSession();
          EventCacheScope.reset();
        });

        repo.resetSession();
        EventCacheScope.snapshot({'2'});
        repo.setActiveUser('1');
        repo.remoteBookmarkFetcher = (_) async {
          fetchCount++;
          if (!returnItems) return [];
          return [
            SponsorTersimpanModel(
              id: '10',
              idUser: '1',
              idEvent: '2',
              idSponsor: 'SPON-001',
              catatan: 'Catatan sinkronisasi otomatis',
              createdAt: DateTime(2026, 12, 12),
            ),
          ];
        };

        await tester.pumpWidget(const MaterialApp(home: SavedSponsorsScreen()));
        await tester.pumpAndSettle();

        expect(fetchCount, 1);
        expect(find.text('Belum Ada Sponsor Sasaran'), findsOneWidget);
        expect(find.text('Muat Ulang'), findsOneWidget);

        returnItems = true;
        await tester.tap(find.text('Muat Ulang'));
        await tester.pumpAndSettle();

        expect(fetchCount, 2);
        expect(find.text('PT Telkom Indonesia'), findsOneWidget);
        expect(find.text('Catatan sinkronisasi otomatis'), findsOneWidget);
      },
    );
  });
}
