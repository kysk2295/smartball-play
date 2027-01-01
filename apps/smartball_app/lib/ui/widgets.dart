import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_state.dart';
import 'icons.dart';
import 'theme.dart';

/// 화면 전체 배경: 디자인의 radial-gradient(ellipse W% H% at X% Y%, c 0%, #0d0f15 stop%).
class StageBackground extends StatelessWidget {
  const StageBackground({
    super.key,
    required this.color,
    this.center = const Alignment(0, -0.2),
    this.rx = 1.1,
    this.ry = 0.6,
    this.stop = 0.72,
    this.edge,
    this.edgeWidth = 0,
    this.edgeBlur = 60,
    required this.child,
  });

  final Color color;
  final Alignment center;

  /// 타원 반지름 (화면 너비·높이 비율).
  final double rx, ry;
  final double stop;

  /// 안쪽 테두리 빛 (inset box-shadow).
  final Color? edge;
  final double edgeWidth, edgeBlur;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: C.bg),
          // 타원 그라디언트: 원을 세로로 늘린다
          Positioned.fill(
            child: CustomPaint(
              painter: _EllipseGradient(color, center, rx * w, ry * h, stop),
            ),
          ),
          if (edge != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                    painter: _InsetGlow(edge!, edgeWidth, edgeBlur)),
              ),
            ),
          child,
        ],
      );
    });
  }
}

class _EllipseGradient extends CustomPainter {
  _EllipseGradient(this.color, this.center, this.rx, this.ry, this.stop);
  final Color color;
  final Alignment center;
  final double rx, ry, stop;

  @override
  void paint(Canvas canvas, Size size) {
    final c = center.alongSize(size);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(1, ry / rx);
    final r = rx;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color, C.bg],
        stops: [0, stop],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r));
    canvas.drawRect(
        Rect.fromLTRB(
            -size.width * 2, -size.height * 4, size.width * 2, size.height * 4),
        paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EllipseGradient o) =>
      o.color != color || o.center != center || o.rx != rx || o.ry != ry;
}

class _InsetGlow extends CustomPainter {
  _InsetGlow(this.color, this.width, this.blur);
  final Color color;
  final double width, blur;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    if (width > 0) {
      canvas.drawRect(
          r.deflate(width / 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..color = color.withOpacity(0.6));
    }
    // CSS inset box-shadow(0 0 blur): 화면 밖에 굵은 선을 두고 흐리게 → 안쪽으로 번진다
    canvas.save();
    canvas.clipRect(r);
    canvas.drawRect(
        r.inflate(blur / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = blur
          ..color = color.withOpacity(0.35)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur * 0.3));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InsetGlow o) => o.color != color;
}

/// 둥근 알약 (상태 표시).
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.text,
    this.dot,
    this.color = C.text,
    this.bg = const Color(0x0DFFFFFF),
    this.border = C.line,
    this.dashed = false,
    this.fontSize = 13,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    this.minHeight = 0,
    this.onTap,
    this.trailing,
  });

  final String text;
  final Color? dot;
  final Color color;
  final Color? bg;
  final Color? border;
  final bool dashed;
  final double fontSize;
  final EdgeInsets padding;
  final double minHeight;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    Widget body = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: padding,
      decoration: BoxDecoration(
        color: dashed ? null : bg,
        borderRadius: BorderRadius.circular(999),
        border: border == null || dashed ? null : Border.all(color: border!),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    color: dot,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: dot!, blurRadius: 10)])),
            const SizedBox(width: 8),
          ],
          Text(text,
              style: T.b(fontSize, color: color, weight: FontWeight.w500)),
          if (trailing != null) trailing!,
        ],
      ),
    );
    if (dashed && border != null) {
      body = CustomPaint(painter: _DashedPill(border!), child: body);
    }
    if (onTap == null) return body;
    return GestureDetector(
        onTap: onTap, behavior: HitTestBehavior.opaque, child: body);
  }
}

class _DashedPill extends CustomPainter {
  _DashedPill(this.color, {this.radius});
  final Color color;
  final double? radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5),
        Radius.circular(radius ?? size.height / 2));
    final path = Path()..addRRect(rr);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 3), p);
        d += 6;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedPill o) => o.color != color;
}

/// 점선 테두리 상자.
class DashedBox extends StatelessWidget {
  const DashedBox(
      {super.key,
      required this.child,
      this.color = const Color(0xFF303747),
      this.radius = 22});
  final Widget child;
  final Color color;
  final double radius;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _DashedPill(color, radius: radius), child: child);
}

/// 누르면 살짝 작아지는 버튼 껍데기.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, this.onTap, this.semantics});
  final Widget child;
  final VoidCallback? onTap;
  final String? semantics;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semantics,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTap: enabled
            ? () {
                if (app.settings.haptics) HapticFeedback.selectionClick();
                widget.onTap!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: const Duration(milliseconds: 90),
          child: widget.child,
        ),
      ),
    );
  }
}

/// 가장 큰 버튼 (시작! / 한 번 더!). 위는 밝고 아래 3px이 진해서 눌리게 생겼다.
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
    this.textColor = const Color(0xFF1B1606),
    this.height = 62,
    this.fontSize = 24,
    this.icon,
  });
  final String label;
  final Color color;
  final Color textColor;
  final VoidCallback? onTap;
  final double height, fontSize;
  final String? icon;

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(color);
    final light = hsl
        .withLightness((hsl.lightness + 0.1).clamp(0.0, 0.92))
        .toColor();
    final dark = hsl
        .withLightness((hsl.lightness - 0.22).clamp(0.0, 1.0))
        .toColor();
    final r = BorderRadius.circular(height / 2);
    final off = onTap == null;
    return Press(
      onTap: onTap,
      child: Opacity(
        opacity: off ? 0.45 : 1,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            borderRadius: r,
            color: dark,
            boxShadow: [
              BoxShadow(
                  color: color.withOpacity(0.28),
                  blurRadius: 30,
                  offset: const Offset(0, 12)),
            ],
          ),
          padding: const EdgeInsets.only(bottom: 3),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [light, color],
              ),
              border: Border(
                  top: BorderSide(color: Colors.white.withOpacity(0.35))),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Ic(icon!, size: fontSize * 0.85, color: textColor),
                  const SizedBox(width: 8),
                ],
                Text(label, style: T.d(fontSize, color: textColor)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 테두리 버튼 (말로 고치기 / 홈으로).
class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    this.icon,
    required this.onTap,
    this.height = 52,
    this.bg = C.glass,
    this.fontSize = 15,
  });
  final String label;
  final String? icon;
  final VoidCallback? onTap;
  final double height;
  final Color bg;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(height / 2),
            border: Border.all(color: C.line),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Ic(icon!, size: 18, color: C.text),
                const SizedBox(width: 8)
              ],
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.b(fontSize,
                        color: onTap == null ? C.muted : C.text,
                        weight: FontWeight.w500)),
              ),
            ],
          ),
        ),
      );
}

/// 둥근 아이콘 버튼.
class CircleButton extends StatelessWidget {
  const CircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 44,
    this.iconSize = 20,
    this.bg = C.glass,
    this.fg = C.text,
    this.border = C.line,
    this.semantics,
  });
  final String icon;
  final VoidCallback? onTap;
  final double size, iconSize;
  final Color bg, fg;
  final Color? border;
  final String? semantics;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        semantics: semantics,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: border == null ? null : Border.all(color: border!),
          ),
          alignment: Alignment.center,
          child: Ic(icon, size: iconSize, color: fg),
        ),
      );
}

/// 아래 탭 4개: 화면 아래에 떠 있는 유리판. 선택된 탭 뒤로 옅은 판이 미끄러진다.
class BottomTabs extends StatelessWidget {
  const BottomTabs(
      {super.key,
      required this.index,
      required this.onTap,
      this.translucent = false});
  final int index;
  final ValueChanged<int> onTap;
  final bool translucent;

  static final _items = [
    (Ic.home, '홈'),
    (Ic.grid, '게임'),
    (Ic.bars, '기록'),
    (Ic.bluetooth, '공'),
  ];

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(26);
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 6, 14, context.bottomPad(16)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: const [
            BoxShadow(
                color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 14))
          ],
        ),
        child: ClipRRect(
          borderRadius: r,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              height: 66,
              decoration: BoxDecoration(
                color: const Color(0xD1161924),
                borderRadius: r,
                border: Border.all(color: C.line),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: LayoutBuilder(builder: (context, c) {
                final w = c.maxWidth / _items.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutBack,
                      left: w * index + (w - 72) / 2,
                      top: 6,
                      width: 72,
                      height: 54,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0x12FFFFFF),
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < _items.length; i++)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: i == index,
                              label: _items[i].$2,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => onTap(i),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Ic(_items[i].$1,
                                        size: 24,
                                        color:
                                            i == index ? C.text : C.faint),
                                    const SizedBox(height: 3),
                                    Text(_items[i].$2,
                                        style: T.b(11,
                                            color: i == index
                                                ? C.text
                                                : C.faint,
                                            weight: FontWeight.w500,
                                            height: 1.2)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// 링크처럼 보이는 글자 버튼.
class TextLink extends StatelessWidget {
  const TextLink(this.label,
      {super.key, required this.onTap, this.color = C.listen, this.size = 13});
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(label, style: T.b(size, color: color)),
        ),
      );
}

/// 아이콘 사각 배지 (게임 카드).
class IconTile extends StatelessWidget {
  const IconTile(
      {super.key,
      required this.icon,
      required this.fg,
      required this.bg,
      this.size = 34,
      this.radius = 11,
      this.iconSize = 20});
  final String icon;
  final Color fg, bg;
  final double size, radius, iconSize;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(radius)),
        alignment: Alignment.center,
        child: Ic(icon, size: iconSize, color: fg),
      );
}

/// 빛나는 동그라미 점.
class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 8});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}
