import 'dart:convert';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/constants/api_constants.dart';
import 'package:spontan/core/services/api_service.dart';
import 'package:spontan/core/services/session_data.dart';
import 'package:spontan/models/app_constants.dart';
import 'package:spontan/models/kebutuhan_model.dart';
import 'package:spontan/models/proposal_model.dart';
import 'package:spontan/repositories/kebutuhan_repository.dart';
import 'package:spontan/repositories/notification_repository.dart';
import 'package:spontan/repositories/proposal_repository.dart';
import 'package:spontan/screens/proposal_pdf_preview_screen.dart';
import 'package:spontan/services/notification_service.dart';

void main() {
  group('Modul 2 Fase 4: Model JSON Normalization (PRD §7.2 vs Flutter)', () {
    test('ProposalModel.fromJson mendukung id_event/event_id, id_sponsor/sponsor_id, dan status lowercase', () {
      final proposal = ProposalModel.fromJson({
        'id_proposal': 42,
        'id_event': 7,
        'id_sponsor': 'SPON-001',
        'isi_proposal': 'Surat pengantar resmi panitia kegiatan.',
        'file_dokumen': '/docs/proposal.pdf',
        'status': 'accepted',
        'catatan_sponsor': 'Disetujui paket Gold.',
        'tanggal_kirim': '2026-10-15T10:00:00.000Z',
      });

      expect(proposal.id, '42');
      expect(proposal.eventId, '7');
      expect(proposal.sponsorId, 'SPON-001');
      expect(proposal.status, AppConstants.statusProposalAccepted);
      expect(proposal.catatanSponsor, 'Disetujui paket Gold.');
    });

    test('KebutuhanModel.fromJson mendukung id_event dan event_id', () {
      final item = KebutuhanModel.fromJson({
        'id_kebutuhan': 15,
        'id_event': 9,
        'jenis_kebutuhan': 'Dana',
        'deskripsi': 'Dana konsumsi panitia dan pemateri',
        'nilai_estimasi': 1500000,
        'status': 'Terbuka',
      });

      expect(item.id, '15');
      expect(item.eventId, '9');
      expect(item.nilai, 1500000);
    });
  });

  group('Modul 2 Fase 4: ApiService Endpoints & MockClient Tests', () {
    test('ApiConstants memiliki endpoint kebutuhan dan proposals', () {
      expect(ApiConstants.kebutuhan, endsWith('/kebutuhan'));
      expect(ApiConstants.proposals, endsWith('/proposals'));
    });

    test(
      'CRUD Kebutuhan via ApiService berjalan sesuai kontrak JSON',
      () async {
        final mockClient = MockClient((request) async {
          if (request.method == 'GET' &&
              request.url.path.endsWith('/kebutuhan')) {
            expect(request.url.queryParameters['id_event'], '12');
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [
                  {
                    'id_kebutuhan': 'KB-1',
                    'event_id': '12',
                    'jenis_kebutuhan': 'Dana',
                    'deskripsi': 'Dana Dekorasi',
                    'nilai_estimasi': 500000,
                    'status': 'Terbuka',
                  },
                ],
              }),
              200,
            );
          }

          if (request.method == 'POST' &&
              request.url.path.endsWith('/kebutuhan')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {...body, 'id_kebutuhan': 'KB-99'},
              }),
              201,
            );
          }

          if (request.method == 'PUT' &&
              request.url.path.endsWith('/kebutuhan/KB-99')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({'success': true, 'data': body}),
              200,
            );
          }

          if (request.method == 'DELETE' &&
              request.url.path.endsWith('/kebutuhan/KB-99')) {
            return http.Response(jsonEncode({'success': true}), 200);
          }

          return http.Response(
            jsonEncode({'success': false, 'message': 'Not Found'}),
            404,
          );
        });

        final fetched = await ApiService.getKebutuhanByEvent(
          '12',
          client: mockClient,
        );
        expect(fetched.length, 1);
        expect(fetched.first.id, 'KB-1');

        final created = await ApiService.createKebutuhan(
          KebutuhanModel(
            id: '',
            eventId: '12',
            jenis: 'Barang',
            deskripsi: 'Backdrop panggung',
            nilai: 750000,
          ),
          client: mockClient,
        );
        expect(created.id, 'KB-99');

        final updated = await ApiService.updateKebutuhan(
          KebutuhanModel(
            id: 'KB-99',
            eventId: '12',
            jenis: 'Barang',
            deskripsi: 'Backdrop panggung LED',
            nilai: 1200000,
          ),
          client: mockClient,
        );
        expect(updated.deskripsi, 'Backdrop panggung LED');

        await ApiService.deleteKebutuhan('KB-99', client: mockClient);
      },
    );

    test('Lifecycle Proposal (create, update, submit, cancel, delete, getAll) via ApiService', () async {
      final mockClient = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/proposals')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'id_proposal': 'PROP-API-1',
                  'id_event': '1',
                  'id_sponsor': 'SPON-001',
                  'isi_proposal':
                      'Surat pengajuan kerja sama sponsorship resmi.',
                  'file_dokumen': 'proposal.pdf',
                  'status': 'accepted',
                  'catatan_sponsor': 'Disetujui.',
                },
              ],
            }),
            200,
          );
        }

        if (request.method == 'POST' &&
            request.url.path.endsWith('/proposals')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {...body, 'id_proposal': 'PROP-API-2'},
            }),
            201,
          );
        }

        if (request.method == 'PUT' &&
            request.url.path.endsWith('/proposals/PROP-API-2')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'success': true, 'data': body}),
            200,
          );
        }

        if (request.method == 'PATCH' &&
            request.url.path.endsWith('/proposals/PROP-API-2/submit')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id_proposal': 'PROP-API-2',
                'event_id': '1',
                'sponsor_id': 'SPON-001',
                'isi_proposal': 'Isi proposal final yang sudah diedit.',
                'file_dokumen': 'final.pdf',
                'status': 'Pending',
              },
            }),
            200,
          );
        }

        if (request.method == 'PATCH' &&
            request.url.path.endsWith('/proposals/PROP-API-2/cancel')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id_proposal': 'PROP-API-2',
                'event_id': '1',
                'sponsor_id': 'SPON-001',
                'isi_proposal': 'Isi proposal final yang sudah diedit.',
                'status': 'Cancelled',
                'alasan_pembatalan': body['alasan_pembatalan'],
              },
            }),
            200,
          );
        }

        if (request.method == 'DELETE' &&
            request.url.path.endsWith('/proposals/PROP-API-2')) {
          return http.Response(jsonEncode({'success': true}), 200);
        }

        return http.Response(
          jsonEncode({'success': false, 'message': 'Error'}),
          400,
        );
      });

      final list = await ApiService.getProposals(client: mockClient);
      expect(list.length, 1);
      expect(list.first.status, AppConstants.statusProposalAccepted);

      final created = await ApiService.createProposal(
        ProposalModel(
          id: '',
          eventId: '1',
          sponsorId: 'SPON-001',
          isiProposal: 'Draft awal proposal sponsorship kegiatan.',
        ),
        client: mockClient,
      );
      expect(created.id, 'PROP-API-2');

      final updated = await ApiService.updateProposal(
        created.copyWith(isiProposal: 'Isi proposal final yang sudah diedit.'),
        client: mockClient,
      );
      expect(updated.isiProposal, 'Isi proposal final yang sudah diedit.');

      final submitted = await ApiService.submitProposal(
        'PROP-API-2',
        client: mockClient,
      );
      expect(submitted.status, AppConstants.statusProposalPending);

      final cancelled = await ApiService.cancelProposal(
        'PROP-API-2',
        'Sudah mendapat sponsor utama',
        client: mockClient,
      );
      expect(cancelled.status, AppConstants.statusProposalCancelled);
      expect(cancelled.alasanPembatalan, 'Sudah mendapat sponsor utama');

      await ApiService.deleteProposal('PROP-API-2', client: mockClient);
    });
  });

  group('Modul 2 Fase 4: Repository Sync & Offline Fallback (NFR-05 & NFR-06)', () {
    test('ProposalRepository mendeteksi transisi Pending -> Accepted dan menjaga data saat offline', () async {
      final repo = ProposalRepository.instance;
      final beforeSnapshot = List<ProposalModel>.from(await repo.getAll());

      final testPending = ProposalModel(
        id: 'PROP-SYNC-1',
        eventId: '77',
        sponsorId: 'SPON-001',
        sponsorName: 'PT Telkom Indonesia',
        isiProposal: 'Proposal pending yang menunggu persetujuan sponsor.',
        status: AppConstants.statusProposalPending,
      );
      await repo.add(testPending);

      final notifCountBefore =
          NotificationRepository.instance.notifications.value.length;

      final notified = <ProposalModel>[];
      final synced = await repo.refreshProposalStatuses(
        apiFetcher: () async => [
          ...beforeSnapshot,
          testPending.copyWith(
            status: AppConstants.statusProposalAccepted,
            catatanSponsor: 'Disetujui via API!',
          ),
        ],
        onStatusChanged: notified.add,
      );

      expect(repo.lastSyncUsedFallback, isFalse);
      expect(repo.lastStatusChanges.length, 1);
      expect(repo.lastStatusChanges.first.id, 'PROP-SYNC-1');
      expect(notified.length, 1);
      expect(
        NotificationRepository.instance.notifications.value.length,
        notifCountBefore + 1,
      );
      expect(
        NotificationRepository.instance.notifications.value.first['type'],
        'accepted',
      );
      NotificationRepository.instance.resetSession();
      expect(
        synced.firstWhere((p) => p.id == 'PROP-SYNC-1').status,
        AppConstants.statusProposalAccepted,
      );

      // Uji fallback offline (NFR-06): API gagal -> data terakhir tetap dipertahankan
      final offlineResult = await repo.refreshProposalStatuses(
        apiFetcher: () async => throw const SocketException('Offline'),
      );
      expect(repo.lastSyncUsedFallback, isTrue);
      expect(offlineResult.any((p) => p.id == 'PROP-SYNC-1'), isTrue);

      // Kembalikan state repository agar tidak memengaruhi test lain
      await repo.refreshProposalStatuses(
        apiFetcher: () async => beforeSnapshot,
      );
    });

    test('KebutuhanRepository fallback ke data lokal jika API gagal', () async {
      final repo = KebutuhanRepository();
      const eventId = 'event-sync-fallback-1';
      await repo.add(
        KebutuhanModel(
          id: 'KB-OFF-1',
          eventId: eventId,
          jenis: 'Dana',
          deskripsi: 'Dana Operasional Lokal',
          nilai: 500000,
        ),
      );

      final items = await repo.getByEvent(
        eventId,
        apiFetcher: (_) async => throw const SocketException('Backend mati'),
      );

      expect(items.length, 1);
      expect(items.first.id, 'KB-OFF-1');
      await repo.delete('KB-OFF-1');
    });

    test('KebutuhanRepository & ProposalRepository menyimpan data secara persisten di SharedPreferences', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final kebutuhanRepo = KebutuhanRepository();
      await kebutuhanRepo.initLocalStorage(prefs: prefs);
      await kebutuhanRepo.add(
        KebutuhanModel(
          id: 'KB-LOCAL-1',
          eventId: '501',
          jenis: AppConstants.jenisKebutuhanDana,
          deskripsi: 'Dana Publikasi Lokal',
          nilai: 900000,
        ),
      );

      final proposalRepo = ProposalRepository.instance;
      final snapshot = List<ProposalModel>.from(await proposalRepo.getAll());
      await proposalRepo.initLocalStorage(prefs: prefs);
      await proposalRepo.add(
        ProposalModel(
          id: 'PROP-LOCAL-1',
          eventId: '501',
          sponsorId: 'SPON-001',
          sponsorName: 'PT Telkom Indonesia',
          eventName: 'Tech Day Unand',
          isiProposal: 'Proposal uji persistensi lokal ke SharedPreferences.',
          status: AppConstants.statusProposalDraft,
        ),
      );

      final notifRepo = NotificationRepository.instance;
      await notifRepo.initLocalStorage(prefs: prefs);
      notifRepo.addNotification(
        title: 'Uji Lokal',
        message: 'Notifikasi tersimpan di perangkat.',
        type: 'submitted',
      );
      await notifRepo.flush();

      // Verifikasi data tersimpan di SharedPreferences dan dapat dimuat kembali
      expect(
        prefs.getString('spontan_local_kebutuhan_v1'),
        contains('KB-LOCAL-1'),
      );
      expect(
        prefs.getString('spontan_local_proposals_v1'),
        contains('PROP-LOCAL-1'),
      );
      expect(
        prefs.getString('spontan_local_notifications_v1'),
        contains('Uji Lokal'),
      );

      // Simulasi muat ulang setelah restart aplikasi
      await kebutuhanRepo.initLocalStorage(prefs: prefs);
      final reloadedKebutuhan = await kebutuhanRepo.getByEvent('501');
      expect(reloadedKebutuhan.any((k) => k.id == 'KB-LOCAL-1'), isTrue);

      await proposalRepo.initLocalStorage(prefs: prefs);
      expect(await proposalRepo.getById('PROP-LOCAL-1'), isNotNull);

      // Bersihkan state agar tidak memengaruhi test lain
      await kebutuhanRepo.delete('KB-LOCAL-1');
      await proposalRepo.refreshProposalStatuses(
        apiFetcher: () async => snapshot,
      );
      notifRepo.resetSession();
    });

    test('SessionData.prepareForNavigation mempertahankan notifikasi lokal untuk akun sama dan mereset untuk akun berbeda', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'spontan_auth_token': 'token-user-1',
        'spontan_auth_user':
            '{"id_user":1,"nama":"Dhyva","email":"dhyva@student.unand.ac.id"}',
      });
      final prefs = await SharedPreferences.getInstance();

      final kebutuhanRepo = KebutuhanRepository();
      final proposalRepo = ProposalRepository.instance;
      final notifRepo = NotificationRepository.instance;
      await kebutuhanRepo.initLocalStorage(prefs: prefs);
      await proposalRepo.initLocalStorage(prefs: prefs);
      await notifRepo.initLocalStorage(prefs: prefs);

      await SessionData.prepareForNavigation();
      notifRepo.addNotification(
        title: 'Proposal Terkirim',
        message: 'Proposal baru untuk Seminar Tech dikirim ke Bank Nagari.',
        type: 'submitted',
      );
      await Future<void>.delayed(Duration.zero);

      // Simulasi memasuki MainNavigationScreen lagi dengan akun yang sama (id_user: 1)
      await SessionData.prepareForNavigation();
      expect(
        notifRepo.notifications.value.any(
          (n) => n['title'] == 'Proposal Terkirim',
        ),
        isTrue,
      );
      expect(
        prefs.getString('spontan_local_notifications_v1'),
        contains('Proposal Terkirim'),
      );
      expect(prefs.getString('spontan_local_owner_user_id_v1'), '1');

      // Simulasi berganti ke akun berbeda (id_user: 2)
      await prefs.setString(
        'spontan_auth_user',
        '{"id_user":2,"nama":"Wanda","email":"wanda@student.unand.ac.id"}',
      );
      await SessionData.prepareForNavigation();
      expect(
        notifRepo.notifications.value.any(
          (n) => n['title'] == 'Proposal Terkirim',
        ),
        isFalse,
      );
      expect(prefs.getString('spontan_local_owner_user_id_v1'), '2');

      notifRepo.resetSession();
    });

    test('NotificationService menyimpan pesan FCM masuk ke NotificationRepository tanpa duplikasi', () async {
      await SessionData.signOut(); // Legacy ownerless compatibility in explicit demo scope.
      final notifRepo = NotificationRepository.instance;
      notifRepo.resetSession();
      final beforeCount = notifRepo.notifications.value.length;

      const msg = RemoteMessage(
        messageId: 'fcm-msg-001',
        notification: RemoteNotification(
          title: 'Proposal Disetujui Sponsor!',
          body: 'Bank Nagari menyetujui proposal Seminar Teknologi.',
        ),
        data: {
          'type': 'proposal_detail',
          'status': 'accepted',
          'proposalId': 'PROP-001',
        },
      );

      NotificationService.instance.recordRemoteMessage(msg);
      // Panggilan ulang dengan messageId yang sama tidak menduplikasi notifikasi
      NotificationService.instance.recordRemoteMessage(msg);

      expect(notifRepo.notifications.value.length, beforeCount + 1);
      expect(
        notifRepo.notifications.value.first['title'],
        'Proposal Disetujui Sponsor!',
      );
      expect(notifRepo.notifications.value.first['type'], 'accepted');

      notifRepo.resetSession();
    });

    test('ProposalRepository mencegah pengajuan ganda aktif namun mengizinkan pengajuan ulang bila Rejected', () async {
      // This exercises demo/local rules, not an authenticated offline write queue.
      await SessionData.signOut();
      final repo = ProposalRepository.instance;
      final snapshot = List<ProposalModel>.from(await repo.getAll());

      await repo.add(
        ProposalModel(
          id: 'PROP-DUP-1',
          eventId: '777',
          sponsorId: 'SPON-006',
          isiProposal: 'Proposal awal ke Paragon untuk event uji duplikat.',
          status: AppConstants.statusProposalPending,
        ),
      );

      await expectLater(
        () => repo.add(
          ProposalModel(
            id: 'PROP-DUP-2',
            eventId: '777',
            sponsorId: 'SPON-006',
            isiProposal:
                'Proposal kedua yang seharusnya dicegah saat masih Pending.',
            status: AppConstants.statusProposalDraft,
          ),
        ),
        throwsA(isA<StateError>()),
      );

      // Bila eventId 777 punya proposal Rejected untuk sponsor berbeda, tetap boleh
      await repo.add(
        ProposalModel(
          id: 'PROP-REJ-1',
          eventId: '777',
          sponsorId: 'SPON-001',
          isiProposal: 'Proposal yang ditolak sponsor sebelumnya untuk diuji.',
          status: AppConstants.statusProposalRejected,
        ),
      );
      await repo.add(
        ProposalModel(
          id: 'PROP-REJ-RETRY',
          eventId: '777',
          sponsorId: 'SPON-001',
          isiProposal: 'Pengajuan ulang setelah proposal sebelumnya ditolak.',
          status: AppConstants.statusProposalDraft,
        ),
      );
      expect(await repo.getById('PROP-REJ-RETRY'), isNotNull);

      await repo.refreshProposalStatuses(apiFetcher: () async => snapshot);
      NotificationRepository.instance.resetSession();
    });

    test('ProposalPdfPreviewScreen.resolveDocumentUrl memetakan path server dan mengabaikan path lokal', () {
      final serverUri = ProposalPdfPreviewScreen.resolveDocumentUrl(
        'proposal-documents/123e4567-e89b-12d3-a456-426614174000.pdf',
      );
      expect(
        serverUri?.toString(),
        '${ApiConstants.baseUrl}/proposal-documents/123e4567-e89b-12d3-a456-426614174000.pdf',
      );

      final localUri = ProposalPdfPreviewScreen.resolveDocumentUrl(
        '/data/user/0/com.spontan.spontan/cache/proposal.pdf',
      );
      expect(localUri, isNull);
    });
  });
}
