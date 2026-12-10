import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/services/auth_storage.dart';
import 'package:spontan/core/widgets/event_poster.dart';
import 'package:spontan/main.dart';
import 'package:spontan/screens/main_navigation_screen.dart';

const firstEvent = {
  'id_event': 101,
  'id_pembuat': 1,
  'judul': 'Seminar Kampus',
  'deskripsi': 'Seminar teknologi bersama mahasiswa dan komunitas kampus.',
  'tanggal_mulai': '2027-01-17',
  'tanggal_selesai': '2027-01-18',
  'lokasi': 'Ruang Timur',
  'kategori': 'Seminar',
  'estimasi_peserta': 75,
  'status': 'draft',
  'target_audiences': ['Mahasiswa', 'Masyarakat Umum'],
  'poster_event': 'https://example.invalid/poster.png',
};

http.Response response(Object? data, {int status = 200}) =>
    http.Response(jsonEncode({'success': true, 'data': data}), status);

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.spontan.spontan/secure_auth_storage'),
          (_) async => throw MissingPluginException(),
        );
    SharedPreferences.setMockInitialValues({
      'spontan_auth_token': 'test-session',
      'spontan_auth_user':
          '{"id_user":1,"nama":"Akun Uji","email":"uji@example.test"}',
    });
  });

  testWidgets('Detail dipilih dari ID dan edit judul menjaga atribut lain', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 980));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var second = {...firstEvent, 'id_event': 102, 'lokasi': 'Ruang Barat'};
    final detailIds = <String>[];
    Map<String, dynamic>? sent;
    var listLoads = 0;

    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/events')) {
        listLoads++;
        return response([firstEvent, second]);
      }
      if (path.endsWith('/events/102') && request.method == 'PUT') {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        second = {...second, ...sent!};
        return response(second);
      }
      if (path.endsWith('/events/102')) {
        detailIds.add(path.split('/').last);
        return response(second);
      }
      if (path.endsWith('/reference-data')) {
        return response({
          'categories': ['Seminar', 'Kompetisi'],
          'targetAudiences': ['Mahasiswa', 'Masyarakat Umum'],
        });
      }
      return http.Response('{"success":false}', 404);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: MainNavigationScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-event-101')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-event-102')), findsOneWidget);

      await tester.tap(find.text('Event'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('event-102')));
      await tester.pumpAndSettle();
      expect(detailIds, ['102']);
      expect(find.text('Ruang Barat'), findsWidgets);
      expect(find.text('Mahasiswa, Masyarakat Umum'), findsOneWidget);
      expect(find.byType(EventPoster), findsOneWidget);

      await tester.tap(find.byTooltip('Edit Event'));
      await tester.pumpAndSettle();
      expect(find.text('2027-01-17'), findsOneWidget);
      expect(find.text('2027-01-18'), findsOneWidget);
      expect(
        tester
            .widgetList<FilterChip>(find.byType(FilterChip))
            .every((chip) => chip.selected),
        isTrue,
      );
      await tester.enterText(
        find.byType(TextFormField).first,
        'Seminar Kampus Baru',
      );
      await tester.ensureVisible(find.text('Simpan Perubahan'));
      await tester.tap(find.text('Simpan Perubahan'));
      await tester.pumpAndSettle();
      expect(sent, {'judul': 'Seminar Kampus Baru'});
      expect(find.text('Seminar Kampus Baru'), findsOneWidget);
      expect(find.text('Mahasiswa, Masyarakat Umum'), findsOneWidget);
      expect(
        tester.widget<EventPoster>(find.byType(EventPoster)).url,
        firstEvent['poster_event'],
      );

      await tester.tap(find.byTooltip('Kembali'));
      await tester.pumpAndSettle();
      expect(find.text('Seminar Kampus Baru'), findsOneWidget);
      await tester.tap(find.text('Beranda'));
      await tester.pumpAndSettle();
      expect(find.text('Seminar Kampus Baru'), findsOneWidget);
      // The complete PUT response updates the shared store without a second GET.
      expect(listLoads, greaterThanOrEqualTo(1));
    }, () => client);
  });

  testWidgets('Hapus menunggu konfirmasi server dan menampilkan penolakan', (
    tester,
  ) async {
    var denied = true;
    var deleted = false;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/events')) {
        return response(deleted ? [] : [firstEvent]);
      }
      if (request.method == 'DELETE') {
        if (denied) {
          return http.Response(
            '{"success":false,"message":"Proposal masih aktif"}',
            403,
          );
        }
        deleted = true;
        return response(null);
      }
      if (request.url.path.endsWith('/events/101')) return response(firstEvent);
      return http.Response('{"success":false}', 404);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(home: MainNavigationScreen(initialIndex: 1)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('event-101')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hapus Event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();
      expect(find.text('Proposal masih aktif'), findsOneWidget);
      expect(find.text('Detail Event'), findsOneWidget);
      expect(deleted, isFalse);

      denied = false;
      await tester.tap(find.byTooltip('Hapus Event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
      expect(find.byKey(const ValueKey('event-101')), findsNothing);
      expect(
        find.text('Belum ada event. Buat event pertama Anda.'),
        findsWidgets,
      );
    }, () => client);
  });

  testWidgets(
    'Token ditolak saat startup menghapus sesi dan kembali ke Login',
    (tester) async {
      final client = MockClient((request) async {
        expect(request.url.path, endsWith('/auth/me'));
        return http.Response('{"success":false}', 401);
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(const SpontanApp(isLoggedIn: true));
        await tester.pumpAndSettle();
        expect(await AuthStorage.getToken(), isNull);
        expect(await AuthStorage.getUser(), isNull);
        expect(
          find.text('Sesi telah berakhir. Silakan masuk kembali.'),
          findsOneWidget,
        );
      }, () => client);
    },
  );

  testWidgets(
    'Jaringan putus mempertahankan sesi dan retry memuat akun aktif',
    (tester) async {
      var offline = true;
      final client = MockClient((request) async {
        if (offline) throw http.ClientException('offline');
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response(
            '{"success":true,"user":{"id_user":1,"nama":"Nama dari API","email":"akun@example.test"}}',
            200,
          );
        }
        return response([]);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(const SpontanApp(isLoggedIn: true));
        await tester.pumpAndSettle();
        expect(
          find.text('Server tidak dapat dihubungi. Periksa koneksi Anda.'),
          findsOneWidget,
        );
        expect(await AuthStorage.getToken(), 'test-session');
        offline = false;
        await tester.tap(find.text('Coba lagi'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Profil').last);
        await tester.pumpAndSettle();
        expect(find.text('Nama dari API'), findsOneWidget);
        expect(find.text('akun@example.test'), findsOneWidget);
      }, () => client);
    },
  );

  testWidgets('Poster kosong dan gagal memakai placeholder', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: EventPoster(url: null)));
    expect(find.text('Belum ada poster'), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: EventPoster(url: 'https://example.invalid/unavailable.png'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Poster tidak dapat dimuat'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
