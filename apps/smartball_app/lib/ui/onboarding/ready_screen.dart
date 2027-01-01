import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../ball_stage.dart';
import '../home/home_tab.dart' show cssAt;
import '../look.dart';
import '../play/result_view.dart' show joinNames;
import '../theme.dart';
import '../welcome_screen.dart' show openShell;
import '../widgets.dart';

/// 처음 설정 끝: "준비 끝!" + 공 이름 + 아이들 → 놀러 가기.
class ReadyScreen extends StatefulWidget {
  const ReadyScreen({super.key, this.ballName, this.kids});

  /// 공 별명. 없으면 연결된 공(또는 가상 공 A)의 별명을 읽는다.
  final String? ballName;

  /// 아이들. 없으면 이 폰의 닉네임 목록.
  final List<Profile>? kids;

  @override
  State<ReadyScreen> createState() => _ReadyScreenState();
}

class _ReadyScreenState extends State<ReadyScreen> {
  late List<Profile> _kids = widget.kids ?? const [];
  late final String? _ball = widget.ballName ?? _readBallName();
  bool _going = false;

  @override
  void initState() {
    super.initState();
    if (widget.kids == null) unawaited(_load());
    // 손에 든 공도 같이 축하
    app.ballAll(BallLight.win);
    if (app.settings.haptics) HapticFeedback.mediumImpact();
  }

  Future<void> _load() async {
    final ps = await app.profiles.list().catchError((_) => <Profile>[]);
    if (mounted) setState(() => _kids = ps);
  }

  static String? _readBallName() {
    final ls = app.balls.connected;
    final l = ls.where((l) => !l.isVirtual).firstOrNull ?? ls.firstOrNull;
    return app.settings.ballNameOf(chipId: l?.chipId, slot: l?.slot ?? 'A');
  }

  Future<void> _go() async {
    if (_going) return;
    _going = true;
    await app.settings.setWelcomeDone();
    if (!mounted) return;
    openShell?.call(context);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final names = [for (final k in _kids) k.nickname];
    final who = [...names.take(4), if (_ball != null) _ball];
    final line = who.isEmpty ? '놀 준비 됐어!' : '${joinNames(who)}, 놀 준비 됐어!';
    final top = context.topPad(96);
    final colors = [
      C.win,
      C.speak,
      C.listen,
      C.text,
      for (final k in _kids) C.profileColor(k.color),
    ];

    return Scaffold(
      body: StageBackground(
        color: const Color(0xFF103626),
        center: cssAt(50, 24),
        rx: 1.1,
        ry: 0.55,
        stop: 0.7,
        child: Stack(
          children: [
            if (!still)
              Positioned.fill(
                child: IgnorePointer(
                  child: _Confetti(origin: top + 110, colors: colors),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(22, top, 22, context.bottomPad(34)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 230,
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        _Pulse(still: still),
                        BallStage(
                          mood: still ? BallMood.still : BallMood.win,
                          size: 176,
                          tilt: -14,
                          decor: false,
                          glow: C.win,
                        ),
                      ],
                    ),
                  ),
                  if (_ball != null) ...[
                    const SizedBox(height: 4),
                    Center(
                      child: Pill(
                        text: _ball,
                        dot: C.win,
                        fontSize: 15,
                        bg: C.win.withOpacity(0.12),
                        border: C.win.withOpacity(0.4),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  _Pop(
                    still: still,
                    delay: 120,
                    child: Text('준비 끝!',
                        textAlign: TextAlign.center, style: T.d(44)),
                  ),
                  const SizedBox(height: 8),
                  Text(line,
                      textAlign: TextAlign.center,
                      style: T.b(17, color: C.soft, height: 1.4)),
                  const SizedBox(height: 26),
                  if (_kids.isNotEmpty)
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 18,
                      runSpacing: 14,
                      children: [
                        for (var i = 0; i < _kids.length; i++)
                          _Pop(
                            still: still,
                            delay: 300 + 110 * i,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Avatar(_kids[i].nickname,
                                    C.profileColor(_kids[i].color),
                                    size: 58),
                                const SizedBox(height: 8),
                                Text(_kids[i].nickname,
                                    style: T.b(14,
                                        color: C.soft,
                                        weight: FontWeight.w500)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  const Spacer(),
                  BigButton(
                    label: '놀러 가기',
                    color: C.win,
                    textColor: const Color(0xFF062014),
                    height: 62,
                    fontSize: 23,
                    onTap: _go,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 공 뒤에서 천천히 숨 쉬는 초록 빛.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.still});
  final bool still;
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void initState() {
    super.initState();
    if (!widget.still) _t.repeat(reverse: true);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _t,
        builder: (_, __) => Halo(C.win.withOpacity(0.26 + 0.12 * _t.value),
            size: 290 + 30 * _t.value, stop: 0.62),
      );
}

/// 튀어나오며 나타나기 ([delay] ms 뒤).
class _Pop extends StatefulWidget {
  const _Pop({required this.child, required this.delay, required this.still});
  final Widget child;
  final int delay;
  final bool still;
  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
      value: widget.still ? 1 : 0);
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    if (!widget.still) {
      _wait = Timer(Duration(milliseconds: widget.delay), () {
        if (mounted) _t.forward();
      });
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _t,
        builder: (_, child) => Opacity(
          opacity: _t.value.clamp(0, 1),
          child: Transform.scale(
              scale: 0.6 + 0.4 * Curves.easeOutBack.transform(_t.value),
              child: child),
        ),
        child: widget.child,
      );
}

// ---- 꽃가루 (결과 화면과 같은 식) ----

class _Confetti extends StatefulWidget {
  const _Confetti({required this.origin, required this.colors});
  final double origin;
  final List<Color> colors;

  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 3400))
    ..forward();
  final _bits = () {
    final rnd = math.Random(11);
    return [
      for (var i = 0; i < 110; i++)
        _Bit(
          dx: (rnd.nextDouble() - 0.5) * 80,
          vx: (rnd.nextDouble() - 0.5) * 11,
          vy: -rnd.nextDouble() * 10 - 3,
          r: rnd.nextDouble() * 6,
          vr: (rnd.nextDouble() - 0.5) * 0.3,
          w: 5 + rnd.nextDouble() * 6,
          h: 9 + rnd.nextDouble() * 7,
          color: i,
          round: i % 3 == 0,
        ),
    ];
  }();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => _c.isCompleted
            ? const SizedBox.shrink()
            : CustomPaint(
                painter: _ConfettiPainter(
                    _bits, _c.value * 3.4, widget.origin, widget.colors)),
      );
}

class _Bit {
  const _Bit({
    required this.dx,
    required this.vx,
    required this.vy,
    required this.r,
    required this.vr,
    required this.w,
    required this.h,
    required this.color,
    required this.round,
  });
  final double dx, vx, vy, r, vr, w, h;
  final int color;
  final bool round;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.bits, this.age, this.origin, this.colors);
  final List<_Bit> bits;
  final double age, origin;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    // 중력 0.22, 공기 0.99 (60fps 한 칸 식을 시간으로)
    final f = age * 60;
    final drag = (1 - math.pow(0.99, f)) / 0.01;
    final fade = math.max(0.0, 1 - age / 3.2);
    final floor = origin + 420;
    for (final b in bits) {
      final x = size.width / 2 + b.dx + b.vx * drag;
      final y = origin + 0.9 * (b.vy * f + 0.11 * f * (f + 1));
      final a = fade * math.max(0.0, 1 - y / floor);
      if (a <= 0) continue;
      final rot = b.r + b.vr * f;
      final p = Paint()
        ..color = colors[b.color % colors.length].withOpacity(a.clamp(0, 1));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      if (b.round) {
        canvas.drawCircle(Offset.zero, b.w / 2, p);
      } else {
        final h = b.h * math.cos(rot * 2).abs();
        canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: b.w, height: h), p);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter o) => o.age != age;
}
