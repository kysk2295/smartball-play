import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// 화면 가운데 3D 공의 상태. 손에 든 실제 공도 같은 색으로 빛난다.
enum BallMood {
  idle,
  listening,
  thinking,
  speaking,
  bomb,
  boom,
  win,
  lose,
  still
}

/// 돌림판 사진 수: 180장(2°씩). 천천히 돌 때도 한 칸이 작아서 끊겨 보이지 않는다.
const ballFrameCount = 180;
const ballFrames = ballFrameCount;
String ballFrame(int i) =>
    'assets/ball/turn_${(i % ballFrames).toString().padLeft(3, '0')}.webp';

bool _precached = false;

/// 앱 시작 때 돌림판 사진을 미리 풀어 둔다 (돌다가 처음 보는 장을 풀면서 멈칫하지 않게).
/// 180장 × 약 0.8MB라 이미지 캐시를 넉넉히 늘린다.
Future<void> precacheBall(BuildContext context) async {
  if (_precached) return;
  _precached = true;
  final cache = PaintingBinding.instance.imageCache;
  if (cache.maximumSizeBytes < 320 << 20) cache.maximumSizeBytes = 320 << 20;
  if (cache.maximumSize < 600) cache.maximumSize = 600;
  // 지금 보이는 쪽부터 8장씩 나눠서
  for (var i = 0; i < ballFrames; i += 8) {
    if (!context.mounted) return;
    await Future.wait([
      for (var k = i; k < i + 8 && k < ballFrames; k++)
        precacheImage(AssetImage(ballFrame(k)), context)
            .catchError((Object _) {}),
    ]);
  }
}

/// 돌아가는 공 + 상태별 빛·고리.
class BallStage extends StatefulWidget {
  const BallStage({
    super.key,
    required this.mood,
    this.size = 236,
    this.level,
    this.tilt = 0,
    this.decor = true,
    this.glow,
  });

  /// 빛 색을 바꿀 때 (게임마다 색).
  final Color? glow;

  final BallMood mood;
  final double size;

  /// 마이크 크기 0~1 (듣기 고리가 반응).
  final ValueListenable<double>? level;

  /// 기울기(도). 디자인의 rotate 값.
  final double tilt;

  /// 바깥 고리·빛을 그릴지.
  final bool decor;

  @override
  State<BallStage> createState() => _BallStageState();
}

class _BallStageState extends State<BallStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t =
      AnimationController(vsync: this, duration: const Duration(seconds: 60))
        ..repeat();

  double _spin = 0; // 누적 프레임 위치
  double _last = 0;
  bool _framesOk = true;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  /// 초당 프레임 수 = 초당 도는 각도 ÷ 한 장의 각도(2°).
  double get _fps =>
      ballFrames /
      360 *
      switch (widget.mood) {
        BallMood.idle => 30, // 12초에 한 바퀴
        BallMood.listening => 40,
        BallMood.thinking => 300, // 빠르게
        BallMood.speaking => 60,
        BallMood.bomb => 90,
        BallMood.boom => 0,
        BallMood.win => 120,
        BallMood.lose => 0,
        BallMood.still => 0,
      };

  Color? get _glow =>
      widget.glow ??
      switch (widget.mood) {
        BallMood.listening => C.listen,
        BallMood.thinking => C.think,
        BallMood.speaking => C.speak,
        BallMood.bomb => C.bomb,
        BallMood.boom => const Color(0xFFFF5050),
        BallMood.win => C.win,
        BallMood.lose => C.lose,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return RepaintBoundary(
        child: AnimatedBuilder(
      animation:
          Listenable.merge([_t, if (widget.level != null) widget.level!]),
      builder: (context, _) {
        final secs = _t.lastElapsedDuration == null
            ? 0.0
            : _t.lastElapsedDuration!.inMicroseconds / 1e6;
        final dt = (secs - _last).clamp(0.0, 0.1);
        _last = secs;
        _spin += dt * _fps;
        final level = widget.level?.value ?? 0;

        var scale = 1.0;
        var dy = 0.0;
        var rot = widget.tilt * math.pi / 180;
        switch (widget.mood) {
          case BallMood.idle:
            scale = 1 + 0.018 * math.sin(secs * 2 * math.pi / 3.2);
          case BallMood.listening:
            scale = 1 + 0.03 * level;
          case BallMood.speaking:
            dy = -10 * (math.sin(secs * 2 * math.pi / 0.7)).abs();
          case BallMood.win:
            dy = -12 * (math.sin(secs * 2 * math.pi / 0.9)).abs() - 10;
          case BallMood.bomb:
            rot += 0.05 * math.sin(secs * 2 * math.pi * 3);
          case BallMood.boom:
            rot += 0.03 * math.sin(secs * 2 * math.pi * 9);
          default:
            break;
        }

        final ball = Transform.translate(
          offset: Offset(0, dy),
          child: Transform.rotate(
            angle: rot,
            child: Transform.scale(scale: scale, child: _image(s)),
          ),
        );

        return SizedBox(
          width: s,
          height: s,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (widget.decor) ..._decor(s, secs, level),
              // 그림자/빛 (CSS drop-shadow 대신 원 모양 그림자)
              Transform.translate(offset: Offset(0, dy), child: _shadow(s)),
              ball,
            ],
          ),
        );
      },
    ));
  }

  Widget _image(double s) {
    final tint = switch (widget.mood) {
      BallMood.boom => const ColorFilter.matrix([
          1.1, 0, 0, 0, 12, //
          0, 0.8, 0, 0, 0,
          0, 0, 0.68, 0, 0,
          0, 0, 0, 1, 0,
        ]),
      BallMood.listening => const ColorFilter.matrix([
          0.86, 0.1, 0.04, 0, 0, //
          0.06, 0.9, 0.04, 0, 0,
          0.06, 0.1, 0.84, 0, 8,
          0, 0, 0, 1, 0,
        ]),
      _ => null,
    };
    Widget img(String path) => Image.asset(
          path,
          width: s,
          height: s,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) {
            _framesOk = false;
            return Image.asset('assets/ball/ball.png', width: s, height: s);
          },
        );
    final Widget frame;
    if (_framesOk && _fps > 0) {
      // 두 장을 겹쳐서 섞는다 → 어떤 속도에서도 끊기지 않음
      final i = _spin.floor();
      final frac = _spin - i;
      frame = Stack(
        children: [
          img(ballFrame(i)),
          if (frac > 0.01) Opacity(opacity: frac, child: img(ballFrame(i + 1))),
        ],
      );
    } else {
      frame = Image.asset('assets/ball/ball.png',
          width: s, height: s, filterQuality: FilterQuality.medium);
    }
    return tint == null
        ? frame
        : ColorFiltered(colorFilter: tint, child: frame);
  }

  Widget _shadow(double s) {
    final g = _glow;
    final d = s * 0.92;
    if (g == null) {
      return Transform.translate(
        offset: Offset(0, s * 0.1),
        child: Container(
          width: d,
          height: d,
          decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [
            BoxShadow(
                color: Color(0x99000000), blurRadius: 40, spreadRadius: -6),
          ]),
        ),
      );
    }
    final strong = widget.mood == BallMood.boom ? 0.95 : 0.78;
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
        BoxShadow(
            color: g.withOpacity(strong),
            blurRadius: s * (s < 120 ? 0.26 : 0.18),
            spreadRadius: 0),
      ]),
    );
  }

  List<Widget> _decor(double s, double secs, double level) {
    Widget circle(double inset,
            {Color? border, double bw = 2, Gradient? fill}) =>
        Positioned(
          left: -inset,
          top: -inset,
          right: -inset,
          bottom: -inset,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: border == null
                    ? null
                    : Border.all(color: border, width: bw),
                gradient: fill,
              ),
            ),
          ),
        );
    RadialGradient glow(Color c, double a, {double stop = 0.65}) =>
        RadialGradient(
          colors: [c.withOpacity(a), c.withOpacity(0)],
          stops: [0, stop],
        );

    switch (widget.mood) {
      case BallMood.idle || BallMood.still:
        return [circle(s * 0.17, fill: glow(const Color(0xFFECF0FF), 0.30))];
      case BallMood.listening:
        final k = s / 236;
        final pulse = 0.5 + 0.5 * math.sin(secs * 2 * math.pi / 1.6);
        return [
          circle((62 + 18 * level + 4 * pulse) * k,
              border: C.listen.withOpacity(0.18 + 0.12 * level)),
          circle((34 + 10 * level) * k,
              border: C.listen.withOpacity(0.38 + 0.2 * level)),
          circle(12 * k, fill: glow(C.listen, 0.55, stop: 0.7)),
        ];
      case BallMood.thinking:
        final k = s / 236;
        return [
          Positioned(
            left: -26 * k,
            top: -26 * k,
            right: -26 * k,
            bottom: -26 * k,
            child: Transform.rotate(
              angle: secs * 2 * math.pi / 1.1,
              child: CustomPaint(painter: _ArcPainter(C.think, 3)),
            ),
          ),
          circle(10 * k, fill: glow(C.think, 0.5, stop: 0.7)),
        ];
      case BallMood.speaking:
        return [circle(s * 0.06, fill: glow(C.speak, 0.35, stop: 0.7))];
      default:
        return const [];
    }
  }
}

/// 디자인의 border-top + border-right(흐림) 고리.
class _ArcPainter extends CustomPainter {
  _ArcPainter(this.color, this.width);
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final rect = r.deflate(width / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.butt;
    // 위쪽 사분원 = 진하게, 오른쪽 = 흐리게 (CSS 원 테두리는 45°에서 나뉨)
    canvas.drawArc(
        rect, -math.pi * 3 / 4, math.pi / 2, false, p..color = color);
    canvas.drawArc(rect, -math.pi / 4, math.pi / 2, false,
        p..color = color.withOpacity(0.4));
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.color != color;
}
