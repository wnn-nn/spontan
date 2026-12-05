import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'camera_session.dart';

CameraSession createCameraSession() => WebCameraSession();

/// Uses only a video track. Late permission grants are released after cancel.
class WebCameraSession implements CameraSession {
  final _video = web.HTMLVideoElement()
    ..autoplay = true
    ..muted = true
    ..playsInline = true
    ..style.width = '100%'
    ..style.height = '100%'
    ..style.objectFit = 'contain'
    ..style.pointerEvents = 'none';
  web.MediaStream? _stream;
  final _closed = Completer<void>();
  bool _stopped = false;
  JSFunction? _onPageHide;
  JSFunction? _onVisibility;

  @override
  Widget buildPreview() => HtmlElementView.fromTagName(
    key: ObjectKey(this),
    tagName: 'div',
    onElementCreated: (element) {
      final container = element as web.HTMLDivElement;
      container.style
        ..width = '100%'
        ..height = '100%';
      if (!_stopped) container.appendChild(_video);
    },
  );

  @override
  Future<void> start() async {
    if (_stopped) return;
    if (!web.window.isSecureContext) {
      throw const CameraCaptureFailure(
        'Kamera web memerlukan HTTPS atau localhost. Buka aplikasi melalui https:// atau http://localhost, lalu coba lagi.',
      );
    }
    final navigator = web.window.navigator;
    if (!navigator.has('mediaDevices') ||
        !navigator.mediaDevices
            .getProperty<JSAny?>('getUserMedia'.toJS)
            .typeofEquals('function')) {
      throw const CameraCaptureFailure(
        'Browser ini belum mendukung akses webcam. Gunakan Chrome terbaru atau pilih foto dari galeri.',
      );
    }
    _onPageHide = ((web.Event _) => stop()).toJS;
    _onVisibility = ((web.Event _) {
      if (web.document.hidden) stop();
    }).toJS;
    web.window.addEventListener('pagehide', _onPageHide);
    web.document.addEventListener('visibilitychange', _onVisibility);
    try {
      final stream = await navigator.mediaDevices
          .getUserMedia(
            web.MediaStreamConstraints(audio: false.toJS, video: true.toJS),
          )
          .toDart;
      if (_stopped) {
        _stopTracks(stream);
        return;
      }
      _stream = stream;
      _video.srcObject = stream;
      await Future.any<void>([
        _video.play().toDart.then<void>((_) {}),
        _closed.future,
      ]).timeout(const Duration(seconds: 15));
    } catch (error) {
      final cancelled = _stopped;
      stop();
      if (cancelled) return;
      String? name;
      try {
        name = (error as JSObject).getProperty<JSString?>('name'.toJS)?.toDart;
      } catch (_) {
        // Dart timeouts and non-DOM errors use the general camera message.
      }
      throw CameraCaptureFailure(browserCameraErrorMessage(name));
    }
  }

  @override
  Future<Uint8List> capture() async {
    if (_stopped || _stream == null) {
      throw const CameraCaptureFailure(
        'Akses kamera sudah berhenti. Tekan Coba Lagi untuk membuka kamera kembali.',
      );
    }
    final width = _video.videoWidth;
    final height = _video.videoHeight;
    if (width <= 0 || height <= 0 || _video.readyState < 2) {
      throw const CameraCaptureFailure(
        'Gambar kamera belum siap. Coba buka kamera kembali.',
      );
    }
    // Keep aspect ratio, and avoid uploading a needlessly large webcam frame.
    final scale = math.min(1.0, 1920 / math.max(width, height));
    final canvas = web.HTMLCanvasElement()
      ..width = math.max(1, (width * scale).round())
      ..height = math.max(1, (height * scale).round());
    final context = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (context == null) {
      throw const CameraCaptureFailure(
        'Foto tidak dapat diproses oleh browser.',
      );
    }
    context.drawImage(_video, 0, 0, canvas.width, canvas.height);
    final result = Completer<web.Blob>();
    canvas.toBlob(
      ((web.Blob? blob) {
        if (blob == null || blob.type != 'image/jpeg') {
          result.completeError(
            const CameraCaptureFailure(
              'Foto tidak dapat disimpan sebagai JPG. Coba lagi atau pilih dari galeri.',
            ),
          );
        } else {
          result.complete(blob);
        }
      }).toJS,
      'image/jpeg',
      0.9.toJS,
    );
    try {
      final blob = await result.future.timeout(const Duration(seconds: 10));
      final buffer = await blob.arrayBuffer().toDart;
      return buffer.toDart.asUint8List();
    } finally {
      stop();
    }
  }

  void _stopTracks(web.MediaStream stream) {
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
  }

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _closed.complete();
    final stream = _stream;
    _stream = null;
    if (stream != null) _stopTracks(stream);
    _video.pause();
    _video.srcObject = null;
    _video.remove();
    if (_onPageHide != null) {
      web.window.removeEventListener('pagehide', _onPageHide);
      _onPageHide = null;
    }
    if (_onVisibility != null) {
      web.document.removeEventListener('visibilitychange', _onVisibility);
      _onVisibility = null;
    }
  }
}
