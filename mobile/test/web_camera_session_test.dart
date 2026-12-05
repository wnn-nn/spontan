@TestOn('browser')
library;

// Run with: flutter test --platform chrome test/web_camera_session_test.dart
// Windows SDK 3.47: powershell -File tool/test_camera_web.ps1
// Browser MediaStream/Canvas APIs are real; input is synthetic, not a real webcam.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/camera/camera_session.dart';
import 'package:spontan/core/camera/camera_session_web.dart';
import 'package:spontan/core/widgets/file_upload_widget.dart';
import 'package:spontan/screens/create_event_screen.dart';
import 'package:web/web.dart' as web;

Future<void> waitForBrowser(
  WidgetTester tester,
  bool Function() ready,
  String description,
) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (ready()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  fail('Browser did not finish: $description');
}

void main() {
  final media = web.window.navigator.mediaDevices;
  late JSFunction original;
  final streams = <web.MediaStream>[];
  final frameTimers = <int>[];

  web.MediaStream syntheticVideo() {
    final canvas = web.HTMLCanvasElement()
      ..width = 640
      ..height = 480;
    final context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    context.fillStyle = '#2563eb'.toJS;
    context.fillRect(0, 0, 640, 480);
    final stream = canvas.captureStream(10);
    // Keep frames flowing after the widget mounts its HTML video element.
    frameTimers.add(
      web.window.setInterval(
        (() => context.fillRect(0, 0, 640, 480)).toJS,
        100.toJS,
      ),
    );
    streams.add(stream);
    return stream;
  }

  setUp(() {
    original = media.getProperty<JSFunction>('getUserMedia'.toJS);
  });
  tearDown(() {
    media.setProperty('getUserMedia'.toJS, original);
    for (final timer in frameTimers) {
      web.window.clearInterval(timer);
    }
    frameTimers.clear();
    for (final stream in streams) {
      for (final track in stream.getTracks().toDart) {
        track.stop();
      }
    }
    streams.clear();
  });

  test('unsupported webcam API is detected before access', () async {
    media.setProperty('getUserMedia'.toJS, null);
    final session = WebCameraSession();
    addTearDown(session.stop);
    await expectLater(
      session.start(),
      throwsA(
        isA<CameraCaptureFailure>().having(
          (e) => e.message,
          'message',
          contains('belum mendukung'),
        ),
      ),
    );
  });

  test(
    'real browser stream produces JPG and stops all tracks after capture',
    () async {
      final stream = syntheticVideo();
      media.setProperty(
        'getUserMedia'.toJS,
        ((web.MediaStreamConstraints constraints) {
          expect(constraints.audio.dartify(), isFalse);
          expect(constraints.video.dartify(), isTrue);
          return Future.value(stream).toJS;
        }).toJS,
      );
      final session = WebCameraSession();
      addTearDown(session.stop);
      await session.start();
      final bytes = await session.capture();
      expect(bytes.take(3), [0xff, 0xd8, 0xff]);
      expect(bytes.length, lessThanOrEqualTo(5 * 1024 * 1024));
      expect(
        stream.getTracks().toDart.every((t) => t.readyState == 'ended'),
        isTrue,
      );
    },
  );

  test('permission granted after cancel releases the late stream', () async {
    final pending = Completer<web.MediaStream>();
    final stream = syntheticVideo();
    media.setProperty(
      'getUserMedia'.toJS,
      ((JSAny? _) => pending.future.toJS).toJS,
    );
    final session = WebCameraSession();
    final opening = session.start();
    session.stop();
    pending.complete(stream);
    await opening;
    expect(
      stream.getTracks().toDart.every((t) => t.readyState == 'ended'),
      isTrue,
    );
  });

  for (final code in ['NotAllowedError', 'NotFoundError', 'NotReadableError']) {
    test('browser $code is mapped to a clear message', () async {
      media.setProperty(
        'getUserMedia'.toJS,
        ((JSAny? _) => JSPromise<web.MediaStream>(
          ((JSFunction resolve, JSFunction reject) {
            reject.callAsFunction(null, web.DOMException('Camera error', code));
          }).toJS,
        )).toJS,
      );
      final session = WebCameraSession();
      addTearDown(session.stop);
      await expectLater(
        session.start(),
        throwsA(
          isA<CameraCaptureFailure>().having(
            (e) => e.message,
            'message',
            browserCameraErrorMessage(code),
          ),
        ),
      );
    });
  }

  testWidgets(
    'Ambil Foto uses webcam, previews bytes and commits only on confirmation',
    (tester) async {
      final oldErrorHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        debugPrintSynchronously(details.toString());
        oldErrorHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = oldErrorHandler);
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final stream = syntheticVideo();
      var requests = 0;
      media.setProperty(
        'getUserMedia'.toJS,
        ((JSAny? _) {
          requests++;
          return Future.value(stream).toJS;
        }).toJS,
      );
      PickedUploadFile? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FileUploadWidget(
              mode: FileUploadMode.image,
              label: 'Foto poster',
              onFileChanged: (file) => picked = file,
            ),
          ),
        ),
      );
      // Native browser promises must run outside the widget test's fake clock.
      await tester.runAsync(() => tester.tap(find.text('Ambil Foto')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await waitForBrowser(tester, () {
        final shutter = find.widgetWithText(FilledButton, 'Ambil Foto');
        return shutter.evaluate().isNotEmpty &&
            tester.widget<FilledButton>(shutter).onPressed != null;
      }, 'start video preview');
      expect(requests, 1);
      expect(find.text('Ambil Foto Poster'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.text('Ambil Foto').last));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await waitForBrowser(
        tester,
        () => find.text('Gunakan Foto').evaluate().isNotEmpty,
        'encode camera frame',
      );
      expect(picked, isNull);
      expect(
        stream.getTracks().toDart.every((t) => t.readyState == 'ended'),
        isTrue,
      );
      await tester.runAsync(() => tester.tap(find.text('Gunakan Foto')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await waitForBrowser(
        tester,
        () => picked != null,
        'validate photo bytes',
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(picked?.extension, '.jpg');
      expect(picked?.imageBytes, isNotEmpty);
      expect(find.bySemanticsLabel('Pratinjau foto poster'), findsOneWidget);
      await tester.tap(find.byTooltip('Hapus foto'));
      await tester.pumpAndSettle();
      expect(picked, isNull);
    },
  );

  testWidgets(
    'cancel webcam preserves event inputs and the existing poster URL',
    (tester) async {
      final oldErrorHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        debugPrintSynchronously(details.toString());
        oldErrorHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = oldErrorHandler);
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(900, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final stream = syntheticVideo();
      media.setProperty(
        'getUserMedia'.toJS,
        ((JSAny? _) => Future.value(stream).toJS).toJS,
      );
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'categories': ['Seminar'],
              'targetAudiences': ['Mahasiswa'],
            },
          }),
          200,
        ),
      );
      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home: CreateEventScreen()));
        await tester.pump(const Duration(milliseconds: 500));
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.first, 'Seminar Teknologi Kampus');
        final url = fields.last;
        await tester.ensureVisible(url);
        await tester.enterText(url, 'https://example.invalid/poster.jpg');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.ensureVisible(find.text('Ambil Foto'));
        await tester.runAsync(() => tester.tap(find.text('Ambil Foto')));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Batal'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          stream.getTracks().toDart.every((t) => t.readyState == 'ended'),
          isTrue,
        );
        expect(
          tester.widget<TextFormField>(fields.first).controller!.text,
          'Seminar Teknologi Kampus',
        );
        expect(
          tester.widget<TextFormField>(fields.last).controller!.text,
          'https://example.invalid/poster.jpg',
        );
        expect(find.text('Poster Seminar AI'), findsNothing);
        expect(tester.takeException(), isNull);
      }, () => client);
    },
  );
}
