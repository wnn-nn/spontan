import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/services/api_service.dart';
import 'package:spontan/core/services/auth_storage.dart';
import 'package:spontan/core/services/event_cache_scope.dart';
import 'package:spontan/core/services/event_reconciler.dart';
import 'package:spontan/core/services/event_store.dart';
import 'package:spontan/core/services/session_data.dart';
import 'package:spontan/core/utils/matching_calculator.dart';
import 'package:spontan/core/utils/product_calendar.dart';
import 'package:spontan/models/event_model.dart';
import 'package:spontan/models/kebutuhan_model.dart';
import 'package:spontan/models/proposal_model.dart';
import 'package:spontan/models/sponsor_model.dart';
import 'package:spontan/models/sponsor_tersimpan_model.dart';
import 'package:spontan/repositories/kebutuhan_repository.dart';
import 'package:spontan/repositories/proposal_repository.dart';
import 'package:spontan/repositories/sponsor_repository.dart';
import 'package:spontan/screens/edit_event_screen.dart';

Map<String, dynamic> eventJson({
  int id = 7,
  String category = 'Seminar',
  List<String> audiences = const ['Mahasiswa'],
}) => {
  'id_event': id,
  'id_pembuat': 1,
  'judul': 'Seminar Teknologi Kampus',
  'deskripsi': 'Seminar teknologi untuk mahasiswa dan masyarakat di kampus.',
  'tanggal_mulai': '2020-01-01',
  'tanggal_selesai': '2020-01-02',
  'lokasi': 'Auditorium Kampus',
  'kategori': category,
  'target_audiences': audiences,
  'estimasi_peserta': 100,
  'status': 'draft',
  'poster_event': null,
};
EventModel event({int id = 7}) => EventModel.fromJson(eventJson(id: id));
http.Response response(Object? value, {int status = 200}) => http.Response(
  jsonEncode({
    'success': status < 400,
    'data': value,
    'message': 'server response',
  }),
  status,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secure = MethodChannel('com.spontan.spontan/secure_auth_storage');

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          secure,
          (_) async => throw MissingPluginException(),
        );
    SharedPreferences.setMockInitialValues({});
    await SessionData.signOut();
    final prefs = await SharedPreferences.getInstance();
    await KebutuhanRepository().initLocalStorage(prefs: prefs);
    await ProposalRepository.instance.initLocalStorage(prefs: prefs);
    SponsorRepository.instance.remoteBookmarkFetcher = null;
  });

  test('T3.2 Jakarta day is independent of device timezone', () {
    expect(
      ProductCalendar.today(now: DateTime.parse('2026-12-08T17:00:00Z')),
      DateTime(2026, 12, 9),
    );
    expect(
      ProductCalendar.today(now: DateTime.parse('2026-12-09T00:00:00+14:00')),
      DateTime(2026, 12, 8),
    );
    expect(event().nextStatus, 'aktif');
  });

  test(
    'T3.1 matching uses updated category/audiences and last valid needs for P3',
    () {
      const sponsor = SponsorModel(
        idSponsor: 's1',
        namaBrand: 'Mitra Kampus',
        industri: 'Pendidikan',
        deskripsi: '',
        preferensiKategori: ['Kompetisi'],
        preferensiTargetAudience: ['Pelajar'],
        preferensiJenisSponsorship: ['Dana'],
      );
      final needs = [
        KebutuhanModel(
          id: '1',
          eventId: '7',
          jenis: 'Dana',
          deskripsi: 'Dana konsumsi',
          nilai: 100,
        ),
      ];
      final before = MatchingCalculator.calculate(
        event: event(),
        sponsor: sponsor,
        kebutuhanList: needs,
      );
      final after = MatchingCalculator.calculate(
        event: EventModel.fromJson(
          eventJson(category: 'Kompetisi', audiences: ['Pelajar']),
        ),
        sponsor: sponsor,
        kebutuhanList: needs,
      );
      expect(
        [before.skorKategori, before.skorAudience, before.skorKebutuhan],
        [0, 0, 30],
      );
      expect(
        [after.skorKategori, after.skorAudience, after.skorKebutuhan],
        [40, 30, 30],
      );
    },
  );

  test(
    'T3.3 API distinguishes omitted poster, URL, null and multipart photo',
    () async {
      await AuthStorage.saveToken('account-a');
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return response(eventJson());
      });
      await http.runWithClient(() async {
        await ApiService.updateEvent(idEvent: 7, lokasi: 'Ruang Baru');
        expect(jsonDecode(requests.last.body), {'lokasi': 'Ruang Baru'});
        await ApiService.updateEvent(
          idEvent: 7,
          posterEvent: 'https://example.invalid/new.png',
        );
        expect(
          jsonDecode(requests.last.body)['poster_event'],
          'https://example.invalid/new.png',
        );
        await ApiService.updateEvent(idEvent: 7, removePoster: true);
        expect(
          jsonDecode(requests.last.body).containsKey('poster_event'),
          true,
        );
        expect(jsonDecode(requests.last.body)['poster_event'], null);
        await ApiService.updateEvent(
          idEvent: 7,
          kategori: 'Kompetisi',
          targetAudiences: ['Pelajar'],
          posterPhoto: (
            bytes: Uint8List.fromList([1, 2, 3]),
            name: 'poster.png',
          ),
        );
        final multipart = utf8.decode(
          requests.last.bodyBytes,
          allowMalformed: true,
        );
        expect(requests.last.method, 'PUT');
        expect(
          requests.last.headers['content-type'],
          startsWith('multipart/form-data'),
        );
        expect(
          multipart,
          contains('name="poster_file"; filename="poster.png"'),
        );
        expect(multipart, contains('["Pelajar"]'));
        expect(multipart, isNot(contains('name="poster_event"')));
      }, () => client);
    },
  );

  test('T3.10 late list response cannot undo saved or deleted state', () async {
    final pending = Completer<List<EventModel>>();
    final store = EventStore(
      fetchEvents: () => pending.future,
      reconcileEvents: (_) async {},
    );
    addTearDown(store.dispose);
    final refreshing = store.refresh();
    await store.saved(event(id: 8));
    await store.deleted(7);
    pending.complete([event()]);
    await refreshing;
    await store.saved(event()); // Delayed PUT response that predates DELETE.
    expect(store.items.map((e) => e.idEvent), [8]);
  });

  test('T3.10 newly saved IDs are visible; reconnect prevents stale save resurrection', () async {
    var remote = [event()];
    final store = EventStore(
      fetchEvents: () async => remote,
      reconcileEvents: (ids) async => EventCacheScope.snapshot(ids),
    );
    addTearDown(store.dispose);
    await store.refresh();
    await store.saved(event(id: 8));
    expect(EventCacheScope.isVisible('8'), true);
    remote = [event(id: 8)];
    await store.refresh();
    await store.saved(event());
    expect(store.items.map((e) => e.idEvent), [8]);
  });

  test(
    'T3.1 proposal creation returns server ID for subsequent submit',
    () async {
      await AuthStorage.saveToken('account-a');
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        return response({
          'id_proposal': '901',
          'id_event': '7',
          'id_sponsor': 's1',
          'isi_proposal': 'Permohonan dukungan sponsor kegiatan kampus.',
          'status': request.method == 'POST' ? 'draft' : 'pending',
          'file_dokumen': 'proposal-documents/example.pdf',
        }, status: request.method == 'POST' ? 201 : 200);
      });
      await http.runWithClient(() async {
        final created = await ProposalRepository.instance.add(
          ProposalModel(
            id: 'PROP-LOCAL',
            eventId: '7',
            sponsorId: 's1',
            isiProposal: 'Permohonan dukungan sponsor kegiatan kampus.',
          ),
        );
        expect(created.id, '901');
        await ProposalRepository.instance.submit(created.id);
      }, () => client);
      expect(paths.last, endsWith('/proposals/901/submit'));
    },
  );

  test(
    'T3.10 network failure retains snapshot; 401 and logout clear it',
    () async {
      var status = 200;
      final store = EventStore(
        fetchEvents: () async {
          if (status != 200) throw ApiFailure('failed', statusCode: status);
          return [event()];
        },
        reconcileEvents: (_) async {},
      );
      addTearDown(store.dispose);
      await store.refresh();
      status = 503;
      await store.refresh();
      expect(store.showingOfflineSnapshot, true);
      status = 401;
      await store.refresh();
      expect(store.items, isEmpty);
      status = 200;
      await store.refresh();
      await SessionData.signOut();
      expect(store.items, isEmpty);
    },
  );

  test('T3.10 deletion prunes needs, seeded IDs, proposals, bookmarks and late responses', () async {
    final needs = KebutuhanRepository();
    final item = KebutuhanModel(
      id: 'need-local',
      eventId: '7',
      jenis: 'Dana',
      deskripsi: 'Dana konsumsi',
      nilai: 10,
    );
    await needs.seedDemoIfNeeded('7', [item]);
    await ProposalRepository.instance.add(
      ProposalModel(
        id: 'local-proposal',
        eventId: '7',
        sponsorId: 's1',
        isiProposal: 'Pengajuan sponsor kegiatan kampus.',
      ),
    );
    SponsorRepository.instance.setActiveUser('1');
    await SponsorRepository.instance.toggleSaveSponsor('7', 'SPON-001');
    final pending = Completer<List<KebutuhanModel>>();
    final loading = needs.getByEvent('7', apiFetcher: (_) => pending.future);
    await EventReconciler.deleted(7);
    pending.complete([item]);
    await loading;
    expect(await needs.getByEvent('7'), isEmpty);
    expect(await ProposalRepository.instance.getByEvent('7'), isEmpty);
    expect(SponsorRepository.instance.currentSavedCount, 0);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList('spontan_local_kebutuhan_seeded_v1'),
      isNot(contains('7')),
    );
    expect(EventCacheScope.isDeleted('7'), true);
    await SessionData.signOut();
    expect(EventCacheScope.isDeleted('7'), false);
  });

  test('T3.10 missing active event does not erase proposal history; stale bookmark fetch ignored', () async {
    await ProposalRepository.instance.add(
      ProposalModel(
        id: 'history',
        eventId: '7',
        sponsorId: 's1',
        isiProposal: 'Pengajuan sponsor kegiatan kampus.',
        status: 'Cancelled',
        alasanPembatalan: 'Kegiatan dibatalkan.',
      ),
    );
    final sponsors = SponsorRepository.instance;
    sponsors.setActiveUser('1');
    final pending = Completer<List<SponsorTersimpanModel>>();
    sponsors.remoteBookmarkFetcher = (_) => pending.future;
    final loading = sponsors.refreshSavedSponsors();
    EventCacheScope.snapshot({});
    sponsors.reconcileEvents();
    pending.complete([
      SponsorTersimpanModel(
        id: 'b1',
        idUser: '1',
        idEvent: '7',
        idSponsor: 's1',
        createdAt: DateTime(2026),
      ),
    ]);
    await loading;
    expect(sponsors.currentSavedCount, 0);
    expect(
      (await ProposalRepository.instance.getById('history'))?.alasanPembatalan,
      'Kegiatan dibatalkan.',
    );
  });

  test('T3.10 authenticated failed writes preserve local state without write-sync queue', () async {
    await AuthStorage.saveToken('account-a');
    final client = MockClient((_) async => response(null, status: 503));
    await http.runWithClient(() async {
      await expectLater(
        KebutuhanRepository().add(
          KebutuhanModel(
            id: '',
            eventId: '7',
            jenis: 'Dana',
            deskripsi: 'Dana kegiatan',
            nilai: 10,
          ),
        ),
        throwsA(isA<ApiFailure>()),
      );
      await expectLater(
        ProposalRepository.instance.add(
          ProposalModel(
            id: '',
            eventId: '7',
            sponsorId: 's1',
            isiProposal: 'Pengajuan sponsor kegiatan kampus.',
          ),
        ),
        throwsA(isA<ApiFailure>()),
      );
    }, () => client);
    expect(ProposalRepository.instance.currentItems, isEmpty);
  });

  testWidgets(
    'T3.3 edit poster remove sends explicit null and retains historical dates',
    (tester) async {
      await AuthStorage.saveToken('account-a');
      Map<String, dynamic>? sent;
      final client = MockClient((request) async {
        if (request.method == 'PUT') {
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return response({...eventJson(), ...sent!});
        }
        return response({
          'categories': ['Seminar'],
          'targetAudiences': ['Mahasiswa'],
        });
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(home: EditEventScreen(event: event())),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pertahankan poster'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lepas poster').last);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Simpan Perubahan'),
          350,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Simpan Perubahan'));
        await tester.pumpAndSettle();
        expect(sent, {'poster_event': null});
      }, () => client);
    },
  );

  test(
    'T-NEW-06 disposition archived menghapus event dari daftar aktif namun menjaga histori Rejected/Cancelled',
    () async {
      final client = MockClient((request) async {
        if (request.method == 'DELETE' && request.url.path.endsWith('/events/7')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'message': 'Event diarsipkan untuk menjaga histori proposal.',
              'data': {'id_event': 7, 'disposition': 'archived'},
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'success': true, 'data': []}), 200);
      });

      final store = EventStore(
        fetchEvents: () async => [event(id: 7), event(id: 8)],
        reconcileEvents: (_) async {},
      );
      addTearDown(store.dispose);
      await store.refresh();

      ProposalRepository.instance.resetSession(clearStorage: false);
      await ProposalRepository.instance.add(
        ProposalModel(
          id: 'P-DRAFT',
          eventId: '7',
          sponsorId: 'SPON-001',
          isiProposal: 'Draft yang tidak perlu dipertahankan setelah arsip.',
          status: 'Draft',
        ),
      );
      await ProposalRepository.instance.add(
        ProposalModel(
          id: 'P-REJ',
          eventId: '7',
          sponsorId: 'SPON-002',
          isiProposal: 'Proposal ditolak yang wajib dipertahankan.',
          status: 'Rejected',
          catatanSponsor: 'Anggaran CSR tidak tersedia.',
        ),
      );
      await ProposalRepository.instance.add(
        ProposalModel(
          id: 'P-CAN',
          eventId: '7',
          sponsorId: 'SPON-003',
          isiProposal: 'Proposal dibatalkan yang wajib dipertahankan.',
          status: 'Cancelled',
          alasanPembatalan: 'Event dijadwal ulang ke semester depan.',
        ),
      );

      await AuthStorage.saveToken('account-a');
      late final String disposition;
      await http.runWithClient(() async {
        disposition = await ApiService.deleteEvent(7);
      }, () => client);
      expect(disposition, equals('archived'));

      await store.deleted(7, disposition: disposition);
      expect(store.items.map((e) => e.idEvent), equals([8]));
      expect(
        ProposalRepository.instance.currentItems.map((p) => p.id).toSet(),
        equals({'P-REJ', 'P-CAN'}),
      );
      final cancelled = ProposalRepository.instance.currentItems.firstWhere(
        (p) => p.id == 'P-CAN',
      );
      expect(
        cancelled.alasanPembatalan,
        equals('Event dijadwal ulang ke semester depan.'),
      );
    },
  );
}
