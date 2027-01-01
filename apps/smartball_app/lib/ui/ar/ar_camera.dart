import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../../game/mat.dart';
import '../../services/app_state.dart';
import 'frame_encoder.dart';

/// 카메라 미리보기 + `/vision/track` 반복 (초당 ~4장, 겹치지 않게).
class ArCamera extends ChangeNotifier {
  ArCamera({required this.mat, required this.ball});

  final String mat;
  final String ball;

  CameraController? cam;
  bool ready = false;
  bool noCamera = false;
  String? error;

  TrackResult? last;
  DateTime _lastOk = DateTime(2000);
  Homography? h;
  int frameW = 480, frameH = 640;
  final trail = BallTrail();
  (double, double)? ballMm;

  bool _busy = false;
  bool _streaming = false;
  bool _disposed = false;
  DateTime _lastSent = DateTime(2000);
  static const interval = Duration(milliseconds: 250); // 4 fps

  /// 최근에 찾은 마커 수 (2초 지나면 0).
  int get markers =>
      DateTime.now().difference(_lastOk) < const Duration(seconds: 2)
          ? (last?.markers.length ?? 0)
          : 0;

  /// 그리기용 H (마지막 성공 후 1.5초까지 유지).
  Homography? get drawH =>
      DateTime.now().difference(_lastOk) < const Duration(milliseconds: 1500)
          ? h
          : null;

  Future<void> init() async {
    try {
      final cams = await availableCameras();
      final back = cams
              .where((c) => c.lensDirection == CameraLensDirection.back)
              .firstOrNull ??
          cams.firstOrNull;
      if (back == null) {
        noCamera = true;
        notifyListeners();
        return;
      }
      final c = CameraController(back, ResolutionPreset.veryHigh,
          enableAudio: false, imageFormatGroup: ImageFormatGroup.bgra8888);
      await c.initialize();
      if (_disposed) {
        await c.dispose();
        return;
      }
      cam = c;
      ready = true;
      notifyListeners();
      await startStream();
    } catch (e) {
      noCamera = true;
      error = '카메라를 열 수 없어요 ($e)';
      notifyListeners();
    }
  }

  Future<void> startStream() async {
    final c = cam;
    if (c == null || _streaming || _disposed) return;
    try {
      await c.startImageStream(_onFrame);
      _streaming = true;
    } catch (_) {}
  }

  Future<void> stopStream() async {
    final c = cam;
    if (c == null || !_streaming) return;
    _streaming = false;
    try {
      await c.stopImageStream();
    } catch (_) {}
  }

  void _onFrame(CameraImage image) {
    if (_busy || _disposed) return;
    final now = DateTime.now();
    if (now.difference(_lastSent) < interval) return;
    _busy = true;
    _lastSent = now;
    // 세로 화면: 가로로 오는 센서 사진을 시계 방향 90도
    final raw =
        RawFrame.fromCamera(image, rotate: image.width > image.height ? 90 : 0);
    if (raw == null) {
      _busy = false;
      return;
    }
    unawaited(_send(raw));
  }

  Future<void> _send(RawFrame raw) async {
    try {
      final f = await encodeInBackground(raw);
      final r = await app.api.track(f.jpeg, mat: mat, ball: ball);
      if (_disposed) return;
      frameW = f.width;
      frameH = f.height;
      last = r;
      if (r.h != null) {
        h = r.h;
        _lastOk = DateTime.now();
      }
      final b = r.ball;
      if (b != null) {
        ballMm = (b.x, b.y);
        trail.add(b.x, b.y);
      }
      error = null;
      notifyListeners();
    } catch (e) {
      error = '추적 서버에 연결할 수 없어요';
      if (!_disposed) notifyListeners();
    } finally {
      _busy = false;
    }
  }

  /// 판정용 원본 해상도 사진 1장 (스트림을 잠깐 멈춘다).
  Future<Uint8List?> takeStill() async {
    final c = cam;
    if (c == null) return null;
    await stopStream();
    try {
      final x = await c.takePicture();
      return await x.readAsBytes();
    } catch (_) {
      return null;
    } finally {
      unawaited(startStream());
    }
  }

  void clearTrail() {
    trail.clear();
    ballMm = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final c = cam;
    cam = null;
    if (c != null) {
      if (_streaming) c.stopImageStream().catchError((_) {});
      c.dispose();
    }
    super.dispose();
  }
}
