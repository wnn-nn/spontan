import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/constants/api_constants.dart';
import 'package:spontan/core/widgets/event_poster.dart';
import 'package:spontan/core/widgets/file_upload_widget.dart';
import 'package:spontan/screens/create_event_screen.dart';
import 'package:spontan/screens/event_detail_screen.dart';

const posterReference =
    'event-posters/12345678-1234-4234-8234-123456789abc.png';
const eventTitle = 'Seminar Teknologi Kampus';
const errorMessage = 'Foto poster gagal diunggah. Coba lagi atau hapus foto.';

http.Response jsonResponse(Map<String, Object?> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.spontan.spontan/secure_auth_storage'),
          (_) async => throw MissingPluginException(),
        );
    SharedPreferences.setMockInitialValues({
      'spontan_auth_token': 'test-session',
    });
  });

  testWidgets('Buat Event mengirim foto sekali dan menjaga form saat gagal', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final photos = <http.Request>[];
    final firstResponse = Completer<http.Response>();
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/reference-data')) {
        return jsonResponse({
          'success': true,
          'data': {
            'categories': ['Seminar'],
            'targetAudiences': ['Mahasiswa'],
          },
        });
      }
      expect(request.method, 'POST');
      expect(request.headers['Authorization'], 'Bearer test-session');
      photos.add(request);
      if (photos.length == 1) return firstResponse.future;
      return jsonResponse({
        'success': true,
        'data': {'id_event': 12, 'poster_event': posterReference},
      }, 201);
    });
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC'
      'AAAAC0lEQVR42mP8/x8AAwMCAO+jRHYAAAAASUVORK5CYII=',
    );
    final photo = PickedUploadFile(
      name: 'poster.png',
      path: 'poster.png',
      sizeInBytes: png.length,
      imageBytes: png,
    );

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CreateEventScreen()),
                ),
                child: const Text('Buka form'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka form'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), eventTitle);
      await tester.enterText(
        fields.at(1),
        'Seminar teknologi bersama mahasiswa dan komunitas kampus.',
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seminar').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mahasiswa'));
      for (var date = 0; date < 2; date++) {
        await tester.tap(find.text('Pilih Tanggal').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }
      await tester.enterText(fields.at(2), 'Auditorium Utama');
      await tester.enterText(fields.at(3), '70');

      final uploader = find.byType(FileUploadWidget);
      tester.widget<FileUploadWidget>(uploader).onFileChanged(photo);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Pratinjau foto poster'), findsOneWidget);

      expect(find.text('Poster Seminar AI'), findsNothing);
      expect(find.text('Poster Kompetisi'), findsNothing);
      expect(find.text('Poster Workshop PKM'), findsNothing);
      expect(find.text('Atau pilih contoh poster siap pakai:'), findsNothing);
      final urlField = find.byType(TextFormField).last;
      await tester.ensureVisible(urlField);
      await tester.enterText(urlField, 'https://example.test/poster.jpg');
      await tester.pumpAndSettle();
      expect(tester.widget<FileUploadWidget>(uploader).initialFile, isNull);
      expect(find.byType(EventPoster), findsOneWidget);

      tester.widget<FileUploadWidget>(uploader).onFileChanged(photo);
      await tester.pumpAndSettle();
      expect(find.byType(EventPoster), findsNothing);
      expect(find.bySemanticsLabel('Pratinjau foto poster'), findsOneWidget);

      final submit = find.text('Simpan & Buat Event');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(find.text('Mengunggah foto dan menyimpan…'), findsOneWidget);
      expect(photos, hasLength(1));
      final request = photos.single;
      expect(
        request.headers['content-type'],
        startsWith('multipart/form-data;'),
      );
      final body = latin1.decode(request.bodyBytes);
      expect(body, contains('name="poster_file"; filename="poster.png"'));
      expect(body, contains(latin1.decode(png)));
      expect(body, contains('["Mahasiswa"]'));
      expect(body, contains(eventTitle));
      expect(body, isNot(contains('name="poster_event"')));

      firstResponse.complete(
        jsonResponse({'success': false, 'message': errorMessage}, 503),
      );
      await tester.pumpAndSettle();
      expect(find.text(errorMessage), findsOneWidget);
      expect(find.text(eventTitle), findsOneWidget);
      expect(find.text('Auditorium Utama'), findsOneWidget);
      expect(tester.widget<FileUploadWidget>(uploader).initialFile, photo);

      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(photos, hasLength(2));
      expect(find.text('Buka form'), findsOneWidget);
    }, () => client);
  });

  testWidgets('Detail memuat referensi foto unggahan saat dibuka kembali', (
    tester,
  ) async {
    var detailReads = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/events/12')) {
        detailReads++;
        return jsonResponse({
          'success': true,
          'data': {
            'id_event': 12,
            'judul': eventTitle,
            'poster_event': posterReference,
          },
        });
      }
      return jsonResponse({'success': true, 'data': []});
    });
    await http.runWithClient(() async {
      for (var open = 0; open < 2; open++) {
        await tester.pumpWidget(
          MaterialApp(
            home: EventDetailScreen(key: ValueKey(open), eventId: 12),
          ),
        );
        await tester.pumpAndSettle();
        final poster = find.descendant(
          of: find.byType(EventPoster),
          matching: find.byType(Image),
        );
        expect(
          (tester.widget<Image>(poster).image as NetworkImage).url,
          '${ApiConstants.baseUrl}/$posterReference',
        );
      }
      expect(detailReads, 2);
    }, () => client);
  });
}
