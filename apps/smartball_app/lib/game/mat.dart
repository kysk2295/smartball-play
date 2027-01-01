// 매트 칸 정의(GET /mats/<id>.json)와 호모그래피 (명세 §3-1, §3-3b). 순수 Dart.

import 'dart:math' as math;

/// 3×3 호모그래피 (행 우선). 매트 mm → 이미지 픽셀.
class Homography {
  const Homography(this.m);
  final List<double> m; // 9개

  static Homography? fromJson(Object? j) {
    if (j is! List || j.length != 3) return null;
    final out = <double>[];
    for (final row in j) {
      if (row is! List || row.length != 3) return null;
      for (final v in row) {
        if (v is! num) return null;
        out.add(v.toDouble());
      }
    }
    return Homography(out);
  }

  /// (x, y) mm → (u, v) 픽셀. 뒤로 넘어가면 null.
  (double, double)? apply(double x, double y) {
    final w = m[6] * x + m[7] * y + m[8];
    if (w.abs() < 1e-9) return null;
    return ((m[0] * x + m[1] * y + m[2]) / w, (m[3] * x + m[4] * y + m[5]) / w);
  }

  /// 네 점 짝으로 H를 푼다 (DLT, h33 = 1). 데모·테스트용.
  static Homography solve(
      List<(double, double)> src, List<(double, double)> dst) {
    assert(src.length == 4 && dst.length == 4);
    final a = List.generate(8, (_) => List<double>.filled(9, 0));
    for (var i = 0; i < 4; i++) {
      final (x, y) = src[i];
      final (u, v) = dst[i];
      a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u];
      a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v];
    }
    // 가우스 소거 (부분 피벗)
    for (var c = 0; c < 8; c++) {
      var p = c;
      for (var r = c + 1; r < 8; r++) {
        if (a[r][c].abs() > a[p][c].abs()) p = r;
      }
      final t = a[c];
      a[c] = a[p];
      a[p] = t;
      final d = a[c][c];
      for (var k = c; k < 9; k++) {
        a[c][k] /= d;
      }
      for (var r = 0; r < 8; r++) {
        if (r == c) continue;
        final f = a[r][c];
        if (f == 0) continue;
        for (var k = c; k < 9; k++) {
          a[r][k] -= f * a[c][k];
        }
      }
    }
    return Homography([for (var i = 0; i < 8; i++) a[i][8], 1]);
  }

  /// 이미지 픽셀을 [sx]배·[sy]배 하고 [ox],[oy]만큼 옮긴 화면 좌표로 가는 H.
  Homography thenScale(double sx, double sy, double ox, double oy) =>
      Homography([
        m[0] * sx + m[6] * ox, m[1] * sx + m[7] * ox, m[2] * sx + m[8] * ox, //
        m[3] * sy + m[6] * oy, m[4] * sy + m[7] * oy, m[5] * sy + m[8] * oy,
        m[6], m[7], m[8],
      ]);
}

sealed class MatZone {
  const MatZone(this.id, this.label);
  final String id;
  final String? label;
}

class CircleZone extends MatZone {
  const CircleZone(super.id, super.label, this.cx, this.cy, this.r);
  final double cx, cy, r;
}

class RectZone extends MatZone {
  const RectZone(super.id, super.label, this.x, this.y, this.w, this.h);
  final double x, y, w, h;
  (double, double) get center => (x + w / 2, y + h / 2);
}

class MatDef {
  const MatDef(
      this.id, this.title, this.width, this.height, this.zones, this.markers);
  final String id;
  final String title;
  final double width, height;
  final List<MatZone> zones;

  /// 마커 id → 중심 mm.
  final Map<int, (double, double)> markers;

  MatZone? zone(String id) {
    for (final z in zones) {
      if (z.id == id) return z;
    }
    return null;
  }

  factory MatDef.fromJson(Map<String, dynamic> j) {
    double d(Object? v) => (v as num).toDouble();
    final size = (j['size_mm'] as List?) ?? const [800, 600];
    final zones = <MatZone>[];
    for (final z in (j['zones'] as List? ?? const [])) {
      if (z is! Map) continue;
      final id = '${z['id']}';
      final label = z['label'] as String?;
      if (z['shape'] == 'circle') {
        final c = z['center_mm'] as List;
        zones.add(CircleZone(id, label, d(c[0]), d(c[1]), d(z['radius_mm'])));
      } else if (z['shape'] == 'rect') {
        final r = z['rect_mm'] as List;
        zones.add(RectZone(id, label, d(r[0]), d(r[1]), d(r[2]), d(r[3])));
      }
    }
    final markers = <int, (double, double)>{};
    final mk = j['markers'];
    if (mk is Map && mk['items'] is List) {
      for (final it in mk['items'] as List) {
        if (it is Map && it['id'] is int && it['center_mm'] is List) {
          final c = it['center_mm'] as List;
          markers[it['id'] as int] = (d(c[0]), d(c[1]));
        }
      }
    }
    return MatDef('${j['id']}', '${j['title'] ?? j['id']}', d(size[0]),
        d(size[1]), zones, markers);
  }
}

/// `POST /vision/track` 응답.
class TrackResult {
  const TrackResult(
      {required this.ok, this.markers = const [], this.h, this.ball, this.ms});
  final bool ok;
  final List<int> markers;
  final Homography? h;

  /// 공 위치: 매트 mm와 보낸 이미지 픽셀.
  final TrackBall? ball;
  final int? ms;

  factory TrackResult.fromJson(Map<String, dynamic> j) {
    final b = j['ball'];
    double? n(Object? v) => v is num ? v.toDouble() : null;
    return TrackResult(
      ok: j['ok'] == true,
      markers: [
        for (final m in (j['markers_found'] as List? ?? const []))
          if (m is int) m
      ],
      h: Homography.fromJson(j['H']),
      ball: b is Map && n(b['x_mm']) != null && n(b['y_mm']) != null
          ? TrackBall(n(b['x_mm'])!, n(b['y_mm'])!, n(b['u']), n(b['v']),
              n(b['confidence']) ?? 0)
          : null,
      ms: (j['ms'] as num?)?.round(),
    );
  }
}

class TrackBall {
  const TrackBall(this.x, this.y, this.u, this.v, this.confidence);
  final double x, y;
  final double? u, v;
  final double confidence;
}

/// 공이 지나간 자리 (mm). 너무 촘촘한 점은 버리고 최근 [max]개만.
class BallTrail {
  BallTrail({this.max = 24, this.minStepMm = 6});
  final int max;
  final double minStepMm;
  final points = <(double, double)>[];

  void add(double x, double y) {
    if (points.isNotEmpty) {
      final (px, py) = points.last;
      if (math.sqrt(math.pow(x - px, 2) + math.pow(y - py, 2)) < minStepMm) {
        return;
      }
    }
    points.add((x, y));
    if (points.length > max) points.removeAt(0);
  }

  void clear() => points.clear();
}

/// 이미지(가로 iw, 세로 ih)를 화면(w×h)에 BoxFit.cover로 그릴 때의 배율과 위치.
({double scale, double dx, double dy}) coverFit(
    double iw, double ih, double w, double h) {
  final s = math.max(w / iw, h / ih);
  return (scale: s, dx: (w - iw * s) / 2, dy: (h - ih * s) / 2);
}
