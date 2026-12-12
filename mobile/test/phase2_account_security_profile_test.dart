import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/constants/api_constants.dart';
import 'package:spontan/core/services/api_service.dart';
import 'package:spontan/core/services/auth_storage.dart';
import 'package:spontan/core/services/event_store.dart';
import 'package:spontan/core/services/session_data.dart';
import 'package:spontan/core/utils/matching_calculator.dart';
import 'package:spontan/models/app_constants.dart';
import 'package:spontan/models/event_model.dart';
import 'package:spontan/models/kebutuhan_model.dart';
import 'package:spontan/models/proposal_model.dart';
import 'package:spontan/models/sponsor_tersimpan_model.dart';
import 'package:spontan/models/user_model.dart';
import 'package:spontan/repositories/proposal_repository.dart';
import 'package:spontan/repositories/sponsor_repository.dart';
import 'package:spontan/screens/home_screen.dart';
import 'package:spontan/screens/main_navigation_screen.dart';
import 'package:spontan/screens/profile_screen.dart';
import 'package:spontan/screens/register_screen.dart';
import 'package:spontan/screens/session_start_screen.dart';

void main() {
  const secureChannel = MethodChannel(
    'com.spontan.spontan/secure_auth_storage',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          secureChannel,
          (_) async => throw MissingPluginException(),
        );
    SponsorRepository.instance.remoteBookmarkFetcher = null;
    await SessionData.signOut();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, null);
    SponsorRepository.instance.remoteBookmarkFetcher = null;
  });

  group('Phase 2 — T2.1 Kebijakan HTTPS Target Nonlokal', () {
    test('ApiConstants menolak HTTP pada domain/host publik dan mengizinkan HTTPS serta loopback', () {
      expect(
        () => ApiConstants.validateBaseUrl(
          'http://api.spontan-cloud.id/api',
          isRelease: false,
        ),
        throwsFormatException,
      );
      expect(
        ApiConstants.validateBaseUrl(
          'https://api.spontan-cloud.id/api/',
          isRelease: true,
        ),
        equals('https://api.spontan-cloud.id/api'),
      );
      expect(
        ApiConstants.validateBaseUrl(
          'http://127.0.0.1:5000/api',
          isRelease: true,
        ),
        equals('http://127.0.0.1:5000/api'),
      );
      // LAN privat diizinkan pada debug, namun wajib HTTPS pada release
      expect(
        ApiConstants.validateBaseUrl(
          'http://10.228.126.191:5000/api',
          isRelease: false,
        ),
        equals('http://10.228.126.191:5000/api'),
      );
      expect(
        () => ApiConstants.validateBaseUrl(
          'http://10.228.126.191:5000/api',
          isRelease: true,
        ),
        throwsFormatException,
      );
    });
  });

  group('Phase 2 — T2.2 Validasi Form Registrasi & Auto-Login', () {
    testWidgets(
      'RegisterScreen memvalidasi NIM 10 digit, prodi >= 3, konfirmasi password, dan auto-login',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        Map<String, dynamic>? registeredPayload;
        final client = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/auth/register') && request.method == 'POST') {
            registeredPayload =
                jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'success': true,
                'token': 'jwt-new-student',
                'user': {
                  'id_user': 15,
                  'nama': registeredPayload!['nama'],
                  'email': registeredPayload!['email'],
                  'nim': registeredPayload!['nim'],
                  'program_studi': registeredPayload!['program_studi'],
                  'foto_profil': null,
                },
              }),
              201,
            );
          }
          if (path.endsWith('/events') || path.endsWith('/proposals')) {
            return http.Response(
              jsonEncode({'success': true, 'data': []}),
              200,
            );
          }
          return http.Response(jsonEncode({'success': false}), 404);
        });

        await http.runWithClient(() async {
          await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));

          await tester.enterText(
            find.byKey(const ValueKey('register-nama-field')),
            'AB',
          );
          await tester.enterText(
            find.byKey(const ValueKey('register-nim-field')),
            '12345',
          );
          await tester.enterText(
            find.byKey(const ValueKey('register-prodi-field')),
            'SI',
          );
          await tester.enterText(
            find.byKey(const ValueKey('register-email-field')),
            'CITRA@Student.Unand.ac.id',
          );
          await tester.enterText(
            find.byKey(const ValueKey('register-password-field')),
            'Rahasia123',
          );
          await tester.enterText(
            find.byKey(const ValueKey('register-confirm-password-field')),
            'Beda123',
          );

          await tester.tap(find.text('Daftar Sekarang'));
          await tester.pump();

          expect(find.text('Nama lengkap minimal 3 karakter'), findsOneWidget);
          expect(
            find.text('NIM harus terdiri dari tepat 10 digit angka'),
            findsOneWidget,
          );
          expect(find.text('Program studi minimal 3 karakter'), findsOneWidget);
          expect(
            find.text('Konfirmasi password tidak cocok dengan password'),
            findsOneWidget,
          );
          expect(registeredPayload, isNull);

          // Perbaiki input menjadi valid
          await tester.enterText(
            find.byKey(const ValueKey('register-nama-field')),
            '  Citra Mahasiswa  ',
          );
          await tester.enterText(
            find.byKey(const ValueKey('register-nim-field')),
            '2411521099',
          );
          await tester.enterText(
            find.byKey(const ValueKey('register-prodi-field')),
            '  Sistem Informasi  ',
          );
          await tester.enterText(
            find.byKey(const ValueKey('register-confirm-password-field')),
            'Rahasia123',
          );

          await tester.tap(find.text('Daftar Sekarang'));
          await tester.pumpAndSettle();

          expect(registeredPayload?['nama'], 'Citra Mahasiswa');
          expect(registeredPayload?['nim'], '2411521099');
          expect(registeredPayload?['program_studi'], 'Sistem Informasi');
          expect(registeredPayload?['email'], 'citra@student.unand.ac.id');
          expect(find.text('Halo, Citra'), findsOneWidget);
        }, () => client);
      },
    );
  });

  group('Phase 2 — T2.3 Keystore Channel, Penolakan Respons Sesi Lama, & 5xx vs 401', () {
    test('AuthStorage memakai Android Keystore channel, memigrasi token plaintext lama, dan menghapusnya saat logout', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      String? encryptedStore;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureChannel, (call) async {
            switch (call.method) {
              case 'writeToken':
                final args = call.arguments as Map<dynamic, dynamic>;
                encryptedStore = args['token'] as String?;
                return true;
              case 'readToken':
                return encryptedStore;
              case 'deleteToken':
                encryptedStore = null;
                return true;
            }
            return null;
          });

      SharedPreferences.setMockInitialValues({
        'spontan_auth_token': 'legacy-plaintext-jwt',
      });
      final prefs = await SharedPreferences.getInstance();

      // Migrasi otomatis saat pembacaan pertama
      final migrated = await AuthStorage.getToken();
      expect(migrated, 'legacy-plaintext-jwt');
      expect(encryptedStore, 'legacy-plaintext-jwt');
      expect(prefs.getString('spontan_auth_token'), isNull);

      // Simpan token baru hanya ke secure channel
      await AuthStorage.saveToken('fresh-keystore-jwt');
      expect(encryptedStore, 'fresh-keystore-jwt');
      expect(prefs.getString('spontan_auth_token'), isNull);

      // Logout menghapus dari secure channel & memori
      await SessionData.signOut();
      expect(encryptedStore, isNull);
      expect(AuthStorage.cachedToken, isNull);
    });

    test('Respons lambat Akun A diabaikan (isStaleSession) setelah logout dan login Akun B', () async {
      await AuthStorage.saveToken('token-account-A');
      final slowResponseA = Completer<http.Response>();

      final client = MockClient((request) {
        if (request.headers['Authorization'] == 'Bearer token-account-A') {
          return slowResponseA.future;
        }
        return Future.value(
          http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'id_event': 202,
                  'id_pembuat': 2,
                  'judul': 'Event Resmi Akun B',
                  'deskripsi':
                      'Deskripsi kegiatan resmi milik Akun B di kampus.',
                  'tanggal_mulai': '2027-02-10',
                  'tanggal_selesai': '2027-02-11',
                  'lokasi': 'Aula B',
                  'kategori': 'Seminar',
                  'estimasi_peserta': 60,
                  'status': 'draft',
                  'target_audiences': ['Mahasiswa'],
                },
              ],
            }),
            200,
          ),
        );
      });

      await http.runWithClient(() async {
        final inFlightA = ApiService.getMyEvents();

        // Sebelum request A selesai, user logout dan login sebagai Akun B
        await SessionData.signOut();
        await AuthStorage.saveToken('token-account-B');

        // Sekarang respons terlambat Akun A tiba (bahkan membawa 200 OK data Akun A)
        slowResponseA.complete(
          http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'id_event': 101,
                  'id_pembuat': 1,
                  'judul': 'Event Rahasia Akun A',
                  'deskripsi':
                      'Tidak boleh bocor ke Akun B setelah ganti sesi.',
                  'tanggal_mulai': '2027-02-01',
                  'tanggal_selesai': '2027-02-02',
                  'lokasi': 'Aula A',
                  'kategori': 'Seminar',
                  'estimasi_peserta': 100,
                  'status': 'draft',
                  'target_audiences': ['Mahasiswa'],
                },
              ],
            }),
            200,
          ),
        );

        await expectLater(
          inFlightA,
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.isStaleSession,
              'isStaleSession',
              isTrue,
            ),
          ),
        );

        final eventsB = await ApiService.getMyEvents();
        expect(eventsB.single.judul, 'Event Resmi Akun B');
        expect(AuthStorage.expiredSession.value, isNull);
      }, () => client);
    });

    testWidgets(
      'SessionStartScreen mempertahankan token pada error 503 dan mengizinkan retry',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'spontan_auth_token': 'valid-token-503',
        });
        var serverDown = true;
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            if (serverDown) {
              return http.Response(
                jsonEncode({
                  'success': false,
                  'message': 'Layanan sedang pemeliharaan.',
                }),
                503,
              );
            }
            return http.Response(
              jsonEncode({
                'success': true,
                'user': {
                  'id_user': 2,
                  'nama': 'Wanda Uji B',
                  'email': 'wanda@student.unand.ac.id',
                  'nim': null,
                  'program_studi': null,
                },
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'success': true, 'data': []}), 200);
        });

        await http.runWithClient(() async {
          await tester.pumpWidget(
            const MaterialApp(home: SessionStartScreen()),
          );
          await tester.pumpAndSettle();

          expect(find.text('Layanan sedang pemeliharaan.'), findsOneWidget);
          expect(await AuthStorage.getToken(), 'valid-token-503');

          serverDown = false;
          await tester.tap(find.text('Coba lagi'));
          await tester.pumpAndSettle();

          expect(find.text('Halo, Wanda'), findsOneWidget);
        }, () => client);
      },
    );

    testWidgets(
      'SessionStartScreen mengizinkan Lanjut Mode Offline bila user cache tersedia dan menolak pada 401',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'spontan_auth_token': 'cached-offline-token',
          'spontan_auth_user': jsonEncode({
            'id_user': 1,
            'nama': 'Dhyva Offline',
            'email': 'dhyva@student.unand.ac.id',
          }),
        });
        final offlineClient = MockClient(
          (request) async => throw http.ClientException('offline', request.url),
        );

        await http.runWithClient(() async {
          await tester.pumpWidget(
            const MaterialApp(home: SessionStartScreen()),
          );
          await tester.pumpAndSettle();

          expect(find.text('Lanjut Mode Offline'), findsOneWidget);
          await tester.tap(find.text('Lanjut Mode Offline'));
          await tester.pumpAndSettle();

          expect(find.text('Halo, Dhyva'), findsOneWidget);
        }, () => offlineClient);
      },
    );
  });

  group('Phase 2 — T2.4 Identitas Aktual, Penghapusan Angka Dummy, & Pembaruan Reaktif', () {
    testWidgets(
      'Beranda & Profil menampilkan 0 (bukan dummy 3) pada akun kosong, metadata akurat, serta reaktif tanpa restart',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1080, 1100));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 1. Akun B (legacy tanpa NIM/prodi, 0 proposal, 0 bookmark)
        SharedPreferences.setMockInitialValues({
          'spontan_auth_token': 'token-user-B',
          'spontan_auth_user': jsonEncode({
            'id_user': 2,
            'nama': 'Wanda Fitriardi',
            'email': 'wanda@student.unand.ac.id',
            'nim': null,
            'program_studi': null,
          }),
        });

        var remoteProposals = <Map<String, dynamic>>[];
        var remoteEvents = <Map<String, dynamic>>[];
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/proposals')) {
            if (request.method == 'POST') {
              final created = <String, dynamic>{
                ...jsonDecode(request.body) as Map<String, dynamic>,
                'id_proposal': '904',
              };
              remoteProposals.add(created);
              return http.Response(
                jsonEncode({'success': true, 'data': created}),
                201,
              );
            }
            return http.Response(
              jsonEncode({'success': true, 'data': remoteProposals}),
              200,
            );
          }
          if (request.url.path.endsWith('/saved-sponsors')) {
            if (request.method == 'POST') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'id': 501,
                    'id_user': 1,
                    'id_event': int.tryParse(body['id_event'].toString()) ?? 101,
                    'id_sponsor': body['id_sponsor'],
                    'catatan': body['catatan'],
                    'created_at': '2026-12-10T00:00:00.000Z',
                  },
                }),
                201,
              );
            }
            return http.Response(jsonEncode({'success': true, 'data': []}), 200);
          }
          if (request.url.path.endsWith('/events')) {
            return http.Response(
              jsonEncode({'success': true, 'data': remoteEvents}),
              200,
            );
          }
          return http.Response(jsonEncode({'success': false}), 404);
        });

        await http.runWithClient(() async {
          await tester.pumpWidget(
            const MaterialApp(home: MainNavigationScreen()),
          );
          await tester.pumpAndSettle();

          expect(find.text('Halo, Wanda'), findsOneWidget);
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('home-active-proposal-count')),
                )
                .data,
            equals('0'),
          );
          expect(find.text('Belum ada pengajuan proposal'), findsOneWidget);

          // Buka tab Profil Akun B
          await tester.tap(find.text('Profil'));
          await tester.pumpAndSettle();

          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-user-nama')))
                .data,
            equals('Wanda Fitriardi'),
          );
          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-tile-id')))
                .data,
            equals('#2'),
          );
          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-tile-nim')))
                .data,
            equals('Belum dilengkapi'),
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('profile-tile-proposals')),
                )
                .data,
            equals('Belum ada proposal'),
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('profile-tile-bookmarks')),
                )
                .data,
            equals('Belum ada tersimpan'),
          );

          // 2. Simulasi ganti sesi ke Akun A dengan metadata akademik lengkap & stub bookmark Wanda
          await SessionData.signOut();
          // Bookmark and proposals refer to existing server events in Phase 3.
          remoteEvents = [
            for (final id in [101, 102, 103, 104, 999])
              {
                'id_event': id,
                'id_pembuat': 1,
                'judul': 'Event Kampus $id',
                'deskripsi': 'Kegiatan resmi mahasiswa Universitas Andalas.',
                'tanggal_mulai': '2027-01-01',
                'tanggal_selesai': '2027-01-02',
                'lokasi': 'Kampus',
                'kategori': 'Seminar',
                'estimasi_peserta': 100,
                'target_audiences': ['Mahasiswa'],
                'status': 'draft',
              },
          ];
          SponsorRepository.instance.remoteBookmarkFetcher = (userId) async => [
            SponsorTersimpanModel(
              id: 'BM-A1',
              idUser: userId,
              idEvent: '101',
              idSponsor: 'SPON-001',
              createdAt: DateTime(2026, 12, 9),
            ),
            SponsorTersimpanModel(
              id: 'BM-A2',
              idUser: userId,
              idEvent: '101',
              idSponsor: 'SPON-002',
              createdAt: DateTime(2026, 12, 9),
            ),
          ];
          remoteProposals = [
            {
              'id_proposal': '901',
              'id_event': '102',
              'id_sponsor': 'SPON-001',
              'isi_proposal': 'Surat pengantar resmi panitia kegiatan kampus.',
              'status': 'pending',
            },
            {
              'id_proposal': '902',
              'id_event': '103',
              'id_sponsor': 'SPON-002',
              'isi_proposal': 'Surat pengantar resmi seminar nasional.',
              'status': 'accepted',
            },
            {
              'id_proposal': '903',
              'id_event': '104',
              'id_sponsor': 'SPON-005',
              'isi_proposal': 'Draft awal pengajuan media partner.',
              'status': 'draft',
            },
          ];

          await AuthStorage.saveToken('token-user-A');
          await AuthStorage.saveUser(
            UserModel.fromJson({
              'id_user': 1,
              'nama': 'Anggun Meika Candra',
              'email': 'anggun@student.unand.ac.id',
              'nim': '2411521012',
              'program_studi': 'Sistem Informasi',
            }),
          );

          await tester.pumpWidget(
            const MaterialApp(
              home: MainNavigationScreen(key: ValueKey('nav-user-A')),
            ),
          );
          await tester.pumpAndSettle();

          // Beranda Akun A: 2 Proposal Aktif (1 Pending + 1 Accepted), bukan dummy 3!
          expect(find.text('Halo, Anggun'), findsOneWidget);
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('home-active-proposal-count')),
                )
                .data,
            equals('2'),
          );
          expect(find.text('Total 3 riwayat pengajuan'), findsOneWidget);

          // Profil Akun A menampilkan NIM, Prodi, Proposal & Stub Bookmark
          await tester.tap(find.text('Profil'));
          await tester.pumpAndSettle();

          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-tile-id')))
                .data,
            equals('#1'),
          );
          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-tile-nim')))
                .data,
            equals('2411521012'),
          );
          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-tile-prodi')))
                .data,
            equals('Sistem Informasi'),
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('profile-tile-proposals')),
                )
                .data,
            equals('3 Proposal (2 Aktif)'),
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('profile-tile-bookmarks')),
                )
                .data,
            equals('2 Perusahaan'),
          );

          // 3. Mutasi tanpa restart: tambah 1 bookmark & tambah 1 proposal pending baru
          await SponsorRepository.instance.toggleSaveSponsor('101', 'SPON-003');
          await ProposalRepository.instance.add(
            ProposalModel(
              id: 'LOCAL-DRAFT-99',
              eventId: '999',
              sponsorId: 'SPON-003',
              isiProposal: 'Pengajuan baru yang langsung memperbarui ringkasan tanpa restart.',
              status: AppConstants.statusProposalPending,
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('profile-tile-bookmarks')),
                )
                .data,
            equals('3 Perusahaan'),
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('profile-tile-proposals')),
                )
                .data,
            equals('4 Proposal (3 Aktif)'),
          );

          // Ketuk Riwayat Proposal di Profil -> berpindah ke tab Proposal
          await tester.tap(find.text('Riwayat Proposal'));
          await tester.pumpAndSettle();
          expect(find.text('Ajukan Proposal'), findsOneWidget);
        }, () => client);
      },
    );
  });

  group('Phase 2A — T-NEW-01, T-NEW-02, T-NEW-08 (Audit Lanjutan)', () {
    testWidgets(
      'T-NEW-01 HomeScreen tidak menampilkan skor dummy pada akun 0 event dan memakai MatchingCalculator saat event tersedia',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1080, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final emptyStore = EventStore(
          fetchEvents: () async => const [],
          reconcileEvents: (_) async {},
        );
        addTearDown(emptyStore.dispose);
        await emptyStore.refresh();

        await tester.pumpWidget(
          MaterialApp(home: HomeScreen(events: emptyStore)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('home-sponsor-empty-event-notice')),
          findsOneWidget,
        );
        expect(find.text('100%'), findsNothing);
        expect(find.text('85%'), findsNothing);
        expect(find.text('3 dari 3 kriteria terpenuhi'), findsNothing);
        expect(
          find.byKey(const ValueKey('home-sponsor-card-SPON-001')),
          findsOneWidget,
        );

        final activeEvent = EventModel(
          idEvent: 77,
          idPembuat: 1,
          judul: 'Seminar Nasional Teknologi Unand',
          deskripsi: 'Seminar nasional inovasi digital mahasiswa Universitas Andalas.',
          tanggalMulai: '2027-05-10',
          tanggalSelesai: '2027-05-11',
          lokasi: 'Auditorium Unand',
          kategori: 'Seminar',
          estimasiPeserta: 250,
          status: 'aktif',
          targetAudiences: const ['Mahasiswa'],
        );

        final populatedStore = EventStore(
          fetchEvents: () async => [activeEvent],
          reconcileEvents: (_) async {},
        );
        addTearDown(populatedStore.dispose);
        await populatedStore.refresh();

        await tester.pumpWidget(
          MaterialApp(
            home: HomeScreen(
              key: const ValueKey('home-with-event'),
              events: populatedStore,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('home-sponsor-empty-event-notice')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('home-sponsor-reference-event')),
          findsOneWidget,
        );
        expect(
          find.text('Berdasarkan event: Seminar Nasional Teknologi Unand'),
          findsOneWidget,
        );

        final telkom = SponsorRepository.instance.getSponsorById('SPON-001')!;
        final expectedScore = MatchingCalculator.calculate(
          event: activeEvent,
          sponsor: telkom,
          kebutuhanList: const <KebutuhanModel>[],
        ).score;
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('home-sponsor-score-SPON-001')),
              )
              .data,
          equals('$expectedScore%'),
        );
      },
    );

    testWidgets(
      'T-NEW-02 Warna badge status event berbeda di HomeScreen dan pull-to-refresh ProfileScreen memanggil /api/auth/me',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1080, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final events = [
          EventModel(
            idEvent: 1,
            idPembuat: 1,
            judul: 'Event Draft Kampus',
            deskripsi: 'Deskripsi resmi event draft mahasiswa Universitas Andalas.',
            tanggalMulai: '2027-06-01',
            tanggalSelesai: '2027-06-02',
            lokasi: 'Gedung A',
            kategori: 'Seminar',
            estimasiPeserta: 50,
            status: 'draft',
            targetAudiences: const ['Mahasiswa'],
          ),
          EventModel(
            idEvent: 2,
            idPembuat: 1,
            judul: 'Event Aktif Kampus',
            deskripsi: 'Deskripsi resmi event aktif mahasiswa Universitas Andalas.',
            tanggalMulai: '2027-06-05',
            tanggalSelesai: '2027-06-06',
            lokasi: 'Gedung B',
            kategori: 'Kompetisi',
            estimasiPeserta: 120,
            status: 'aktif',
            targetAudiences: const ['Mahasiswa'],
          ),
          EventModel(
            idEvent: 3,
            idPembuat: 1,
            judul: 'Event Selesai Kampus',
            deskripsi: 'Deskripsi resmi event selesai mahasiswa Universitas Andalas.',
            tanggalMulai: '2026-01-05',
            tanggalSelesai: '2026-01-06',
            lokasi: 'Gedung C',
            kategori: 'PKM',
            estimasiPeserta: 80,
            status: 'selesai',
            targetAudiences: const ['Mahasiswa'],
          ),
        ];

        final store = EventStore(
          fetchEvents: () async => events,
          reconcileEvents: (_) async {},
        );
        addTearDown(store.dispose);
        await store.refresh();

        await tester.pumpWidget(MaterialApp(home: HomeScreen(events: store)));
        await tester.pumpAndSettle();

        Color? badgeColor(int id) {
          final container = tester.widget<Container>(
            find.byKey(ValueKey('home-event-status-$id')),
          );
          return (container.decoration as BoxDecoration?)?.color;
        }

        final draftBg = badgeColor(1);
        final aktifBg = badgeColor(2);
        final selesaiBg = badgeColor(3);
        expect(draftBg, isNotNull);
        expect(aktifBg, isNotNull);
        expect(selesaiBg, isNotNull);
        expect({draftBg, aktifBg, selesaiBg}.length, equals(3));

        // Pull-to-refresh ProfileScreen menyegarkan identitas dari GET /api/auth/me
        await AuthStorage.saveToken('token-profile-refresh');
        await AuthStorage.saveUser(
          const UserModel(
            idUser: 1,
            nama: 'Nama Lama',
            email: 'anggun@student.unand.ac.id',
            nim: null,
            programStudi: null,
          ),
        );

        var meCalled = false;
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/auth/me') &&
              request.method == 'GET') {
            meCalled = true;
            return http.Response(
              jsonEncode({
                'success': true,
                'user': {
                  'id_user': 1,
                  'nama': 'Anggun Meika Diperbarui',
                  'email': 'anggun@student.unand.ac.id',
                  'nim': '2411521012',
                  'program_studi': 'Sistem Informasi',
                  'foto_profil': null,
                },
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/proposals')) {
            return http.Response(
              jsonEncode({'success': true, 'data': []}),
              200,
            );
          }
          return http.Response(jsonEncode({'success': false}), 404);
        });

        await http.runWithClient(() async {
          await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-user-nama')))
                .data,
            equals('Nama Lama'),
          );

          await tester.drag(
            find.byType(SingleChildScrollView),
            const Offset(0, 300),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();

          expect(meCalled, isTrue);
          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-user-nama')))
                .data,
            equals('Anggun Meika Diperbarui'),
          );
          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('profile-tile-nim')))
                .data,
            equals('2411521012'),
          );
        }, () => client);
      },
    );

    test(
      'T-NEW-08 ApiConstants menyembunyikan preset HTTP LAN saat release dan memakai SPONTAN_API_BASE_URL HTTPS',
      () async {
        final releasePresets = ApiConstants.presetsFor(
          isRelease: true,
          configuredUrl: 'https://api.spontan.unand.ac.id/api/',
        );
        expect(releasePresets.length, equals(1));
        expect(
          releasePresets.first['url'],
          equals('https://api.spontan.unand.ac.id/api'),
        );
        expect(
          releasePresets.any(
            (p) => p['url']!.contains(ApiConstants.defaultLocalIp),
          ),
          isFalse,
        );

        final debugPresets = ApiConstants.presetsFor(isRelease: false);
        expect(
          debugPresets.any(
            (p) => p['url']!.contains(ApiConstants.defaultLocalIp),
          ),
          isTrue,
        );

        await ApiConstants.init(
          isRelease: true,
          configuredUrl: 'https://api.spontan.unand.ac.id/api/',
        );
        expect(ApiConstants.baseUrl, equals('https://api.spontan.unand.ac.id/api'));

        await expectLater(
          ApiConstants.init(
            isRelease: true,
            configuredUrl: 'http://${ApiConstants.defaultLocalIp}:5000/api',
          ),
          throwsFormatException,
        );

        // Kembalikan baseUrl default untuk tes berikutnya
        await ApiConstants.setBaseUrl('http://127.0.0.1:5000/api');
      },
    );
  });
}
