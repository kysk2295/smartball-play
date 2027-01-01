import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/rule.dart';
import 'icons.dart';
import 'theme.dart';

// 다듬기 v2.1 (docs/design/app_v2_polish.html): 카드 재질, 게임 색, 게임 아이콘, 사람 동그라미.

/// 게임마다 고유 색 하나. 아이콘 타일과 카드 모서리 빛에만 쓴다.
Color gameColor(GameType t) => switch (t) {
      GameType.shakeCount => const Color(0xFFFFCF4D),
      GameType.bombPass => const Color(0xFFFF7A45),
      GameType.freeze => const Color(0xFF6CC6FF),
      GameType.spinTop => const Color(0xFFB48CFF),
      GameType.eggDelivery => const Color(0xFFFF6FAE),
      GameType.targetRoll => const Color(0xFF4FE0A0),
      GameType.curling => const Color(0xFF5AD1E6),
      GameType.bingo => const Color(0xFFFFA94D),
      GameType.colorCall => const Color(0xFFFF8FD6),
      GameType.goal => const Color(0xFF8FD14F),
    };

String gameIcon(GameType t) => switch (t) {
      GameType.shakeCount => Ic.shake,
      GameType.bombPass => Ic.bomb,
      GameType.freeze => Ic.snow,
      GameType.spinTop => Ic.spin,
      GameType.eggDelivery => Ic.egg,
      GameType.targetRoll => Ic.target,
      GameType.curling => Ic.curling,
      GameType.colorCall => Ic.colorGrid,
      GameType.bingo => Ic.bingo,
      GameType.goal => Ic.goal,
    };

/// 떠 있는 카드: 위→아래 그라데이션, 위쪽 테두리에 얇은 빛, 아래 그림자.
/// [tint]를 주면 오른쪽 위 모서리가 그 색으로 은은하게 빛난다.
class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = const EdgeInsets.all(16),
    this.tint,
    this.tintAt = const Alignment(1.15, -1.25),
    this.tintSize = 0.75,
    this.border,
    this.glow,
    this.wash,
    this.flat = false,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final Alignment tintAt;

  /// 모서리 빛 크기 (카드 짧은 변 대비).
  final double tintSize;
  final Color? border;

  /// 바깥 빛 (선택된 카드).
  final Color? glow;

  /// 왼쪽에서 번지는 색 (추천 카드처럼 카드 전체를 물들일 때).
  final Color? wash;

  /// 그림자 없이 (목록 안 작은 칸).
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          if (!flat)
            const BoxShadow(
                color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 8)),
          if (glow != null)
            BoxShadow(color: glow!.withOpacity(0.32), blurRadius: 22),
        ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: CustomPaint(
          painter: _SurfacePainter(
              radius, tint, tintAt, tintSize, border ?? C.line, wash),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class _SurfacePainter extends CustomPainter {
  _SurfacePainter(
      this.radius, this.tint, this.at, this.tsize, this.border, this.wash);
  final double radius;
  final Color? tint;
  final Alignment at;
  final double tsize;
  final Color border;
  final Color? wash;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
        rr,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [C.s2, C.s1],
          ).createShader(rect));
    if (wash != null) {
      canvas.drawRRect(
          rr,
          Paint()
            ..shader = LinearGradient(
              begin: const Alignment(-1, -0.6),
              end: const Alignment(1, 0.6),
              colors: [wash!.withOpacity(0.20), wash!.withOpacity(0.04)],
              stops: const [0, 0.6],
            ).createShader(rect));
    }
    if (tint != null) {
      final c = at.alongSize(size);
      final rad = math.max(70.0, math.min(size.width, size.height) * tsize);
      canvas.drawCircle(
          c,
          rad,
          Paint()
            ..shader = RadialGradient(colors: [
              tint!.withOpacity(0.22),
              tint!.withOpacity(0),
            ], stops: const [
              0,
              0.7
            ]).createShader(Rect.fromCircle(center: c, radius: rad)));
    }
    final inner = rr.deflate(0.5);
    canvas.drawRRect(
        inner,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = border);
    // 위쪽 빛: 위에서 밝고 아래로 사라지는 테두리
    canvas.drawRRect(
        inner,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Color(0x1FFFFFFF), Color(0x00FFFFFF)],
            stops: [0, math.min(1, 28 / size.height)],
          ).createShader(rect));
  }

  @override
  bool shouldRepaint(_SurfacePainter o) =>
      o.tint != tint || o.border != border || o.radius != radius || o.wash != wash;
}

/// 게임 아이콘 타일: 게임 색이 안에서 은은하게 번지고 테두리와 바깥 빛이 있다.
class GameIcon extends StatelessWidget {
  const GameIcon(this.type,
      {super.key, this.size = 48, this.radius, this.iconSize});
  final GameType type;
  final double size;
  final double? radius;
  final double? iconSize;

  @override
  Widget build(BuildContext context) =>
      ColorTile(color: gameColor(type), icon: gameIcon(type), size: size,
          radius: radius, iconSize: iconSize);
}

/// [GameIcon]과 같은 모양, 색과 아이콘을 직접 준다 (매트 타일 등).
class ColorTile extends StatelessWidget {
  const ColorTile(
      {super.key,
      required this.color,
      required this.icon,
      this.size = 48,
      this.width,
      this.radius,
      this.iconSize});
  final Color color;
  final String icon;
  final double size;
  final double? width;
  final double? radius;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final g = color;
    return Container(
      width: width ?? size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius ?? size / 3),
        gradient: RadialGradient(
          center: const Alignment(-0.4, -0.6),
          radius: 1.2,
          colors: [g.withOpacity(0.34), g.withOpacity(0.10)],
        ),
        border: Border.all(color: g.withOpacity(0.40)),
        boxShadow: [BoxShadow(color: g.withOpacity(0.18), blurRadius: 18)],
      ),
      alignment: Alignment.center,
      child: Ic(icon, size: iconSize ?? size * 0.54, color: g),
    );
  }
}

/// 사람 동그라미: 닉네임 첫 글자 + 그 사람 색 테.
class Avatar extends StatelessWidget {
  const Avatar(this.name, this.color, {super.key, this.size = 30});
  final String name;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ch = name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: [Color.lerp(color, Colors.white, 0.4)!, color],
        ),
        boxShadow: [
          const BoxShadow(color: C.bg, spreadRadius: 2),
          BoxShadow(color: color.withOpacity(0.6), spreadRadius: 3),
        ],
      ),
      alignment: Alignment.center,
      child: Text(ch,
          style: T.d(size * 0.47, color: C.bg, height: 1.1),
          textHeightBehavior: const TextHeightBehavior(
              applyHeightToFirstAscent: false,
              applyHeightToLastDescent: false)),
    );
  }
}

/// 인원 · 시간 줄 (작은 아이콘 + 글자).
class MetaRow extends StatelessWidget {
  const MetaRow({super.key, this.people, this.time});
  final String? people, time;

  @override
  Widget build(BuildContext context) {
    Widget item(String icon, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Ic(icon, size: 13, color: C.muted),
            const SizedBox(width: 4),
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.b(12, color: C.muted)),
            ),
          ],
        );
    return Wrap(spacing: 10, runSpacing: 4, children: [
      if (people != null) item(Ic.people, people!),
      if (time != null) item(Ic.clock, time!),
    ]);
  }
}

/// 둥근 빛무리 (공 뒤, 결과 화면 등).
class Halo extends StatelessWidget {
  const Halo(this.color, {super.key, required this.size, this.stop = 0.62});
  final Color color;
  final double size, stop;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
                colors: [color, color.withOpacity(0)], stops: [0, stop]),
          ),
        ),
      );
}

/// 빛나는 상태 점 (연결됨 등).
class Led extends StatelessWidget {
  const Led(this.color, {super.key, this.size = 8});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: color, blurRadius: 10)],
        ),
      );
}
