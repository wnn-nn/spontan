import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spontan/core/camera/camera_capture_dialog.dart';
import 'package:spontan/core/camera/camera_session.dart';

final photo = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC'
  'AAAAC0lEQVR42mP8/x8AAwMCAO+jRHYAAAAASUVORK5CYII=',
);

class FakeCameraSession implements CameraSession {
  final Future<void> Function()? onStart;
  final Future<Uint8List> Function()? onCapture;
  bool stopped = false;
  FakeCameraSession({this.onStart, this.onCapture});

  @override
  Future<void> start() async => onStart?.call();
  @override
  Widget buildPreview() => const ColoredBox(color: Colors.black);
  @override
  Future<Uint8List> capture() async =>
      onCapture == null ? photo : await onCapture!();
  @override
  void stop() => stopped = true;
}

Future<void> openCamera(
  WidgetTester tester,
  CameraSession Function() factory, {
  ValueChanged<Uint8List?>? onResult,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              TextFormField(initialValue: 'Seminar Teknologi Kampus'),
              TextButton(
                onPressed: () async {
                  final result = await showCameraCaptureDialog(
                    context,
                    sessionFactory: factory,
                  );
                  onResult?.call(result);
                },
                child: const Text('Buka Kamera'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Buka Kamera'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('capture stops stream; photo is committed only by Gunakan Foto', (
    tester,
  ) async {
    final session = FakeCameraSession();
    Uint8List? selected;
    await openCamera(
      tester,
      () => session,
      onResult: (value) => selected = value,
    );
    await tester.tap(find.text('Ambil Foto'));
    await tester.pumpAndSettle();
    expect(session.stopped, isTrue);
    expect(selected, isNull);
    expect(find.bySemanticsLabel('Hasil foto kamera'), findsOneWidget);
    await tester.tap(find.text('Gunakan Foto'));
    await tester.pumpAndSettle();
    expect(selected, photo);
    expect(find.text('Seminar Teknologi Kampus'), findsOneWidget);
  });

  testWidgets('retake opens a fresh camera and cancel discards the preview', (
    tester,
  ) async {
    final sessions = <FakeCameraSession>[];
    var finished = false;
    Uint8List? selected;
    await openCamera(
      tester,
      () {
        final session = FakeCameraSession();
        sessions.add(session);
        return session;
      },
      onResult: (value) {
        selected = value;
        finished = true;
      },
    );
    await tester.tap(find.text('Ambil Foto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ulangi'));
    await tester.pumpAndSettle();
    expect(sessions.length, 2);
    expect(sessions.first.stopped, isTrue);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(finished, isTrue);
    expect(selected, isNull);
    expect(sessions.last.stopped, isTrue);
    expect(find.text('Seminar Teknologi Kampus'), findsOneWidget);
  });

  testWidgets(
    'cancel while permission is pending closes immediately and stops late session',
    (tester) async {
      final pending = Completer<void>();
      final session = FakeCameraSession(onStart: () => pending.future);
      await openCamera(tester, () => session);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(session.stopped, isTrue);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('Ambil Foto Poster'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('external pop disposes the camera', (tester) async {
    final session = FakeCameraSession();
    await openCamera(tester, () => session);
    Navigator.of(tester.element(find.byType(CameraCaptureDialog))).pop();
    await tester.pumpAndSettle();
    expect(session.stopped, isTrue);
  });

  testWidgets('permission denial is actionable and can be retried', (
    tester,
  ) async {
    final sessions = <FakeCameraSession>[];
    await openCamera(tester, () {
      final session = FakeCameraSession(
        onStart: sessions.isEmpty
            ? () async => throw CameraCaptureFailure(
                browserCameraErrorMessage('NotAllowedError'),
              )
            : null,
      );
      sessions.add(session);
      return session;
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('Izin kamera ditolak'), findsOneWidget);
    expect(sessions.first.stopped, isTrue);
    await tester.tap(find.text('Coba Lagi'));
    await tester.pumpAndSettle();
    expect(sessions.length, 2);
    expect(find.text('Ambil Foto'), findsOneWidget);
    await tester.tap(find.byTooltip('Tutup kamera'));
    await tester.pumpAndSettle();
    expect(sessions.last.stopped, isTrue);
  });

  testWidgets(
    'hidden application stops capture and requires an explicit retry',
    (tester) async {
      final session = FakeCameraSession();
      await openCamera(tester, () => session);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pumpAndSettle();
      expect(session.stopped, isTrue);
      expect(find.textContaining('Kamera dijeda'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('oversized capture is rejected and releases camera', (
    tester,
  ) async {
    final session = FakeCameraSession(
      onCapture: () async => Uint8List(5 * 1024 * 1024 + 1),
    );
    await openCamera(tester, () => session);
    await tester.tap(find.text('Ambil Foto'));
    await tester.pumpAndSettle();
    expect(find.textContaining('maksimal 5 MB'), findsOneWidget);
    expect(find.text('Gunakan Foto'), findsNothing);
    expect(session.stopped, isTrue);
  });

  testWidgets('closing while encoding cannot pop a second route later', (
    tester,
  ) async {
    final pending = Completer<Uint8List>();
    final session = FakeCameraSession(onCapture: () => pending.future);
    await openCamera(tester, () => session);
    await tester.tap(find.text('Ambil Foto'));
    await tester.pump();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    pending.complete(photo);
    await tester.pumpAndSettle();
    expect(session.stopped, isTrue);
    expect(find.text('Buka Kamera'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('browser errors distinguish missing, busy and rejected cameras', () {
    expect(
      browserCameraErrorMessage('NotFoundError'),
      contains('tidak tersedia'),
    );
    expect(
      browserCameraErrorMessage('NotReadableError'),
      contains('aplikasi lain'),
    );
    expect(
      browserCameraErrorMessage('NotAllowedError'),
      contains('Izin kamera ditolak'),
    );
    expect(browserCameraErrorMessage(null), contains('gagal dibuka'));
  });
}
