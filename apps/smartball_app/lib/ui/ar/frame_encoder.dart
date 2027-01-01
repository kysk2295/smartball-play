import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// 카메라 한 장을 isolate로 넘기기 위한 평범한 데이터.
class RawFrame {
  RawFrame(this.bytes, this.width, this.height, this.rowStride, this.rotate,
      this.bgra);
  final Uint8List bytes;
  final int width, height, rowStride;

  /// 시계 방향 회전(도). 세로 화면이면 90.
  final int rotate;

  /// true = BGRA8888 (iOS), false = YUV420의 Y 평면만(회색).
  final bool bgra;

  static RawFrame? fromCamera(CameraImage c, {required int rotate}) {
    if (c.planes.isEmpty) return null;
    final p = c.planes.first;
    final bgra = c.format.group == ImageFormatGroup.bgra8888;
    return RawFrame(Uint8List.fromList(p.bytes), c.width, c.height,
        p.bytesPerRow, rotate, bgra);
  }
}

class EncodedFrame {
  EncodedFrame(this.jpeg, this.width, this.height);
  final Uint8List jpeg;

  /// 보낸 이미지 크기 (H가 이 픽셀 좌표로 간다).
  final int width, height;
}

/// 긴 변 [maxSide] 이하로 줄이고 돌려서 JPEG.
EncodedFrame encodeFrame(RawFrame f, {int maxSide = 640, int quality = 70}) {
  img.Image im;
  if (f.bgra) {
    im = img.Image.fromBytes(
      width: f.width,
      height: f.height,
      bytes: f.bytes.buffer,
      rowStride: f.rowStride,
      numChannels: 4,
      order: img.ChannelOrder.bgra,
    );
  } else {
    im = img.Image.fromBytes(
      width: f.width,
      height: f.height,
      bytes: f.bytes.buffer,
      rowStride: f.rowStride,
      numChannels: 1,
    );
  }
  final long = im.width > im.height ? im.width : im.height;
  if (long > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(im,
            width: maxSide, interpolation: img.Interpolation.average)
        : img.copyResize(im,
            height: maxSide, interpolation: img.Interpolation.average);
  }
  if (f.rotate % 360 != 0) im = img.copyRotate(im, angle: f.rotate);
  return EncodedFrame(img.encodeJpg(im, quality: quality), im.width, im.height);
}

Future<EncodedFrame> encodeInBackground(RawFrame f) => compute(encodeFrame, f);
