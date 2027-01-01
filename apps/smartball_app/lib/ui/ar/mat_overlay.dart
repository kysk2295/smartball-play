import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../game/mat.dart';
import '../theme.dart';

/// 과녁 고리 색 (안쪽 → 바깥).
const ringColors = [Color(0xFF6FD6FF), Color(0xFFFFD27F), Color(0xFFFFB766)];

/// 매트 칸·공 꼬리를 카메라 화면 위에 그린다.
///
/// [h]는 매트 mm → 보낸 이미지 픽셀(iw×ih). 이미지는 화면에 BoxFit.cover로 깔린다.
class MatOverlayPainter extends CustomPainter {
  MatOverlayPainter({
    required this.mat,
    required this.h,
    required this.imageWidth,
    required this.imageHeight,
    this.fills = const {},
    this.trail = const [],
    this.ball,
    this.ballColor = C.listen,
    this.faint = false,
  });

  final MatDef mat;
  final Homography h;
  final double imageWidth, imageHeight;

  /// 칠할 칸 (칸 id → 색).
  final Map<String, Color> fills;

  /// 공이 지나간 자리 (mm).
  final List<(double, double)> trail;
  final (double, double)? ball;
  final Color ballColor;

  /// 준비 화면: 테두리만 흐리게.
  final bool faint;

  @override
  void paint(Canvas canvas, Size size) {
    final fit = coverFit(imageWidth, imageHeight, size.width, size.height);
    final hs = h.thenScale(fit.scale, fit.scale, fit.dx, fit.dy);
    Offset? p(double x, double y) {
      final r = hs.apply(x, y);
      return r == null ? null : Offset(r.$1, r.$2);
    }

    Path? poly(List<(double, double)> pts) {
      final path = Path();
      for (var i = 0; i < pts.length; i++) {
        final q = p(pts[i].$1, pts[i].$2);
        if (q == null) return null;
        i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
      }
      return path..close();
    }

    Path? zonePath(MatZone z) => switch (z) {
          CircleZone() => poly([
              for (var i = 0; i < 72; i++)
                (
                  z.cx + z.r * math.cos(i * math.pi / 36),
                  z.cy + z.r * math.sin(i * math.pi / 36)
                ),
            ]),
          RectZone() => poly([
              (z.x, z.y),
              (z.x + z.w, z.y),
              (z.x + z.w, z.y + z.h),
              (z.x, z.y + z.h)
            ]),
        };

    // 바깥 칸부터 (큰 원 먼저) 그려야 안쪽이 위에 보인다
    final zones = [...mat.zones]..sort((a, b) {
        double area(MatZone z) =>
            z is CircleZone ? z.r * z.r * 3.14 : (z as RectZone).w * z.h;
        return area(b).compareTo(area(a));
      });
    final ringIndex = <String, int>{};
    final circles = mat.zones.whereType<CircleZone>().toList()
      ..sort((a, b) => a.r.compareTo(b.r));
    for (final (i, c) in circles.indexed) {
      ringIndex[c.id] = i;
    }

    for (final z in zones) {
      final path = zonePath(z);
      if (path == null) continue;
      final fill = fills[z.id];
      final base = ringIndex.containsKey(z.id)
          ? ringColors[ringIndex[z.id]!.clamp(0, 2)]
          : const Color(0xFFBFE9FF);
      if (fill != null) {
        // 고리는 안쪽 원을 빼고 칠한다
        var area = path;
        if (z is CircleZone) {
          final inner = circles.where((c) => c.r < z.r).toList();
          if (inner.isNotEmpty) {
            final hole = zonePath(inner.last);
            if (hole != null) {
              area = Path.combine(PathOperation.difference, path, hole);
            }
          }
        }
        canvas.drawPath(area, Paint()..color = fill.withOpacity(0.42));
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 8
              ..color = fill.withOpacity(0.5)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..color = fill);
      } else {
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = faint ? 4 : 7
              ..color = base.withOpacity(faint ? 0.25 : 0.45)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = faint ? 1.5 : 2.5
              ..color = base.withOpacity(faint ? 0.6 : 0.95));
      }
      if (z is RectZone && z.label != null && !faint) {
        final c = p(z.center.$1, z.center.$2);
        if (c != null) {
          final tp = TextPainter(
            text: TextSpan(
                text: z.label,
                style: T.d(22, color: Colors.white.withOpacity(0.9))),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
        }
      }
    }

    // 공 꼬리
    final pts =
        [for (final t in trail) p(t.$1, t.$2)].whereType<Offset>().toList();
    if (pts.length >= 2) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final q in pts.skip(1)) {
        path.lineTo(q.dx, q.dy);
      }
      final bounds = path.getBounds();
      // 꼬리 끝(오래된 쪽)은 흐리게: 처음 → 마지막 방향 그라디언트
      final shader = ui.Gradient.linear(pts.first, pts.last,
          [ballColor.withOpacity(0.0), ballColor.withOpacity(0.85)]);
      if (bounds.isFinite) {
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = 16
              ..shader = shader
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = 4
              ..shader = ui.Gradient.linear(pts.first, pts.last, [
                Colors.white.withOpacity(0.0),
                Colors.white.withOpacity(0.9)
              ]));
      }
    }

    // 공 표시: 반지름 45mm 원을 투영한 크기
    final b = ball;
    if (b != null) {
      final c = p(b.$1, b.$2);
      final e = p(b.$1 + 45, b.$2);
      if (c != null && e != null) {
        final r = (e - c).distance.clamp(10.0, 60.0);
        canvas.drawCircle(
            c,
            r * 1.6,
            Paint()
              ..shader = ui.Gradient.radial(c, r * 1.6,
                  [ballColor.withOpacity(0.55), ballColor.withOpacity(0)]));
        canvas.drawCircle(c, r * 0.86, Paint()..color = Colors.white);
        canvas.drawCircle(
            c,
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.32
              ..color = ballColor);
      }
    }
  }

  @override
  bool shouldRepaint(MatOverlayPainter oldDelegate) => true;
}
