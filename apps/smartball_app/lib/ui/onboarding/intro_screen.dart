import 'package:flutter/material.dart';

import '../../game/rule.dart';
import '../../services/app_state.dart';
import '../ball_stage.dart';
import '../home/home_tab.dart' show cssAt;
import '../icons.dart';
import '../look.dart';
import '../theme.dart';
import '../widgets.dart';
import 'permission_screen.dart';

// 소개 · 권한 화면에서 같이 쓰는 아이콘 (icons.dart와 같은 선 굵기).
String _svg(String body, {double sw = 1.8}) =>
    '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
    'stroke-width="$sw" stroke-linecap="round" stroke-linejoin="round">$body</svg>';

final icCamera = _svg('<path d="M4 8.5h3.2L9 6h6l1.8 2.5H20V19H4z"/>'
    '<circle cx="12" cy="13.3" r="3.4"/>');
final icTalk = _svg('<path d="M5 6.5h14v9H11l-4 3v-3H5z"/>'
    '<path d="M9 11h.01M12 11h.01M15 11h.01"/>', sw: 2);
final icSpark = _svg('<path d="M12 3v4M12 17v4M3 12h4M17 12h4'
    'M6.3 6.3l2.4 2.4M15.3 15.3l2.4 2.4M6.3 17.7l2.4-2.4M15.3 8.7l2.4-2.4"/>');

/// 처음 켰을 때 보는 소개 3장. 다 보면 권한 안내로.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

// 장마다 무대 빛 색
const _tints = [Color(0xFF2A2716), Color(0xFF0F2A48), Color(0xFF0F2C22)];

class _IntroScreenState extends State<IntroScreen> {
  final _pc = PageController();
  int _page = 0;
  bool _leaving = false;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < 2) {
      final still = MediaQuery.of(context).disableAnimations;
      if (still) {
        _pc.jumpToPage(_page + 1);
      } else {
        _pc.nextPage(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic);
      }
    } else {
      _finish();
    }
  }

  Future<void> _finish() async {
    if (_leaving) return;
    _leaving = true;
    await app.settings.setIntroDone();
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, __, ___) => const PermissionScreen(),
      transitionsBuilder: (_, a, __, c) =>
          FadeTransition(opacity: a, child: c),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == 2;
    return Scaffold(
      body: AnimatedBuilder(
        animation: _pc,
        builder: (context, child) {
          // 넘기는 중에도 무대 빛이 부드럽게 바뀐다
          final p = _pc.hasClients && _pc.position.haveDimensions
              ? (_pc.page ?? 0).clamp(0.0, 2.0)
              : _page.toDouble();
          final i = p.floor().clamp(0, 1);
          final tint = Color.lerp(_tints[i], _tints[i + 1], p - i)!;
          return StageBackground(
            color: tint,
            center: cssAt(50, 30),
            rx: 1.2,
            ry: 0.55,
            stop: 0.72,
            child: child!,
          );
        },
        child: Column(
          children: [
            SizedBox(height: context.topPad(52)),
            // 위: 건너뛰기
            SizedBox(
              height: 44,
              child: Align(
                alignment: Alignment.centerRight,
                child: AnimatedOpacity(
                  opacity: last ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: IgnorePointer(
                    ignoring: last,
                    child: Press(
                      onTap: _finish,
                      semantics: '건너뛰기',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 10),
                        child: Text('건너뛰기',
                            style: T.b(15,
                                color: C.muted, weight: FontWeight.w500)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pc,
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  _Page(
                    title: '공이 친구가 돼요',
                    body: '공이 반짝반짝 빛나고, 나한테 말도 걸어 줘.',
                    visual: _BallFriend(active: _page == 0),
                  ),
                  _Page(
                    title: '말하면 게임이 생겨요',
                    body: '하고 싶은 놀이를 말하면 바로 게임이 돼.',
                    visual: _TalkToGame(active: _page == 1),
                  ),
                  _Page(
                    title: '매트와 카메라로 더 재밌게',
                    body: '매트에 공을 굴리면 카메라가 어디 멈췄는지 봐 줘.',
                    visual: _MatCamera(active: _page == 2),
                  ),
                ],
              ),
            ),
            _Dots(page: _page),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: BigButton(
                label: last ? '시작하기' : '다음',
                color: last ? C.speak : C.text,
                textColor: last ? const Color(0xFF1B1606) : C.bg,
                height: 60,
                fontSize: 22,
                onTap: _next,
              ),
            ),
            SizedBox(height: context.bottomPad(30)),
          ],
        ),
      ),
    );
  }
}

/// 한 장: 위 절반 그림 + 제목 + 한 줄.
class _Page extends StatelessWidget {
  const _Page({required this.title, required this.body, required this.visual});
  final String title, body;
  final Widget visual;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          children: [
            Expanded(
                child: Align(alignment: const Alignment(0, 0.35), child: visual)),
            const SizedBox(height: 18),
            Text(title,
                textAlign: TextAlign.center, style: T.d(32, height: 1.2)),
            const SizedBox(height: 10),
            Text(body,
                textAlign: TextAlign.center,
                style: T.b(16, color: C.muted, height: 1.5)),
            const SizedBox(height: 12),
          ],
        ),
      );
}

class _Dots extends StatelessWidget {
  const _Dots({required this.page});
  final int page;
  @override
  Widget build(BuildContext context) => Semantics(
        label: '${page + 1} / 3',
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 3; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == page ? 24 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == page ? C.text : C.dim,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      );
}

// ───────── 등장 움직임 ─────────

/// 그 장이 보일 때 한 번 재생되는 시간 (0→1). 움직임 줄이기면 바로 1.
class _Play extends StatefulWidget {
  const _Play({required this.active, required this.ms, required this.builder});
  final bool active;
  final int ms;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<_Play> createState() => _PlayState();
}

class _PlayState extends State<_Play> with SingleTickerProviderStateMixin {
  late final _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: widget.ms));

  bool get _still => MediaQuery.of(context).disableAnimations;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still) {
      _c.value = 1;
    } else if (widget.active && _c.value == 0) {
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(_Play old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      if (_still) {
        _c.value = 1;
      } else {
        _c.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: _c, builder: (context, _) => widget.builder(context, _c.value));
}

/// t가 [a, b] 사이에서 톡 튀어나온다.
Widget _pop(double t, double a, double b, Widget child,
    {double dy = 14, double scaleFrom = 0.85}) {
  final k = ((t - a) / (b - a)).clamp(0.0, 1.0);
  final s = Curves.easeOutBack.transform(k);
  return Opacity(
    opacity: Curves.easeOut.transform(k),
    child: Transform.translate(
      offset: Offset(0, dy * (1 - s)),
      child: Transform.scale(scale: scaleFrom + (1 - scaleFrom) * s, child: child),
    ),
  );
}

// ───────── 1장: 공이 친구 ─────────

class _BallFriend extends StatelessWidget {
  const _BallFriend({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) => _Play(
        active: active,
        ms: 1100,
        builder: (context, t) => SizedBox(
          width: 320,
          height: 300,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Positioned(
                  top: 30,
                  child: Halo(C.speak.withOpacity(0.16), size: 300, stop: 0.6)),
              const Positioned(
                top: 70,
                child: BallStage(mood: BallMood.speaking, size: 180, tilt: -10),
              ),
              // 반짝이
              Positioned(
                  left: 34,
                  top: 72,
                  child: _pop(t, 0.3, 0.6, const Led(C.speak, size: 9))),
              Positioned(
                  right: 30,
                  bottom: 38,
                  child: _pop(t, 0.4, 0.7, const Led(C.win, size: 7))),
              Positioned(
                  left: 52,
                  bottom: 58,
                  child: _pop(
                      t, 0.5, 0.8, Ic(icSpark, size: 22, color: C.listen))),
              // 말풍선
              Positioned(
                right: 4,
                top: 8,
                child: _pop(
                  t,
                  0.15,
                  0.6,
                  const _Bubble(
                    text: '안녕! 나랑 놀자!',
                    color: C.speak,
                    textColor: Color(0xFF1B1606),
                    tailLeft: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

/// 말풍선. 아래쪽에 꼬리.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.text,
    required this.color,
    required this.textColor,
    this.tailLeft = false,
    this.border,
    this.font = 17,
  });
  final String text;
  final Color color, textColor;
  final Color? border;
  final bool tailLeft;
  final double font;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _BubblePainter(color, border, tailLeft),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
          child: Text(text, style: T.d(font, color: textColor, height: 1.25)),
        ),
      );
}

class _BubblePainter extends CustomPainter {
  _BubblePainter(this.color, this.border, this.tailLeft);
  final Color color;
  final Color? border;
  final bool tailLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height - 10),
        const Radius.circular(18));
    final x = tailLeft ? 26.0 : size.width - 26;
    final tail = Path()
      ..moveTo(x - 9, size.height - 11)
      ..lineTo(x + (tailLeft ? -6 : 6), size.height)
      ..lineTo(x + 9, size.height - 11)
      ..close();
    final path = Path.combine(
        PathOperation.union, Path()..addRRect(body), tail);
    canvas.drawShadow(path, Colors.black, 6, false);
    canvas.drawPath(path, Paint()..color = color);
    if (border != null) {
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = border!);
    }
  }

  @override
  bool shouldRepaint(_BubblePainter o) =>
      o.color != color || o.border != border || o.tailLeft != tailLeft;
}

// ───────── 2장: 말 → 게임 ─────────

class _TalkToGame extends StatelessWidget {
  const _TalkToGame({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) => _Play(
        active: active,
        ms: 1600,
        builder: (context, t) {
          // 말하는 동안 마이크 고리가 퍼진다
          final ring = (t * 2.2).clamp(0.0, 1.0);
          return SizedBox(
            width: 330,
            height: 300,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 56 + 16 * ring,
                            height: 56 + 16 * ring,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: C.listen
                                      .withOpacity(0.5 * (1 - ring) + 0.12)),
                            ),
                          ),
                          Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: C.listen,
                              boxShadow: [
                                BoxShadow(
                                    color: C.listen.withOpacity(0.5),
                                    blurRadius: 22),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: Ic(Ic.mic, size: 26, color: C.bg),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _pop(
                        t,
                        0.05,
                        0.35,
                        const _Bubble(
                          text: '“폭탄 돌리기 하자,\n우리 셋이야”',
                          color: C.s2,
                          textColor: C.text,
                          border: C.line3,
                          tailLeft: true,
                          font: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // 뚝딱!
                _pop(
                  t,
                  0.38,
                  0.6,
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Transform.rotate(
                        angle: 1.5708,
                        child: Ic(Ic.chevron, size: 22, color: C.think),
                      ),
                      const SizedBox(width: 6),
                      Text('뚝딱!', style: T.d(16, color: C.think)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _pop(
                  t,
                  0.55,
                  0.95,
                  Surface(
                    tint: gameColor(GameType.bombPass),
                    glow: gameColor(GameType.bombPass),
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Row(
                      children: [
                        const GameIcon(GameType.bombPass, size: 54),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('폭탄 돌리기', style: T.d(22)),
                              const SizedBox(height: 4),
                              const MetaRow(people: '3명', time: '2분'),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: C.win.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text('완성!',
                              style: T.b(12.5,
                                  color: C.win, weight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
                  dy: 22,
                  scaleFrom: 0.9,
                ),
              ],
            ),
          );
        },
      );
}

// ───────── 3장: 매트 + 카메라 ─────────

class _MatCamera extends StatelessWidget {
  const _MatCamera({required this.active});
  final bool active;

  static const _cells = [
    GameType.targetRoll,
    GameType.bingo,
    GameType.goal,
    GameType.colorCall,
    GameType.curling,
    GameType.shakeCount,
    GameType.freeze,
    GameType.eggDelivery,
    GameType.spinTop,
  ];

  @override
  Widget build(BuildContext context) => _Play(
        active: active,
        ms: 1700,
        builder: (context, t) {
          // 공이 굴러와서 가운데 칸에 멈춘다
          final roll = Curves.easeOutCubic
              .transform(((t - 0.1) / 0.5).clamp(0.0, 1.0));
          final judged = t > 0.72;
          // 매트는 가운데를 축으로 눕힌다 → 가운데 칸 자리는 그대로 (165, _matTop + 140)
          const matTop = 56.0, cx = 165.0, cy = matTop + 140;
          final near = 1 - roll;
          final ballSize = 52 * (1 + 0.3 * near);
          return SizedBox(
            width: 330,
            height: 340,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // 바닥 매트 (먼 쪽이 좁게 누워 있다)
                Positioned(
                  left: 25,
                  top: matTop,
                  width: 280,
                  height: 280,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.0014)
                      ..rotateX(-0.92),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE9ECF3),
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: const [
                          BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 30,
                              offset: Offset(0, 16)),
                        ],
                      ),
                      child: GridView.count(
                        crossAxisCount: 3,
                        padding: EdgeInsets.zero,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        children: [
                          for (final (i, g) in _cells.indexed)
                            _MatCell(
                              color: gameColor(g),
                              icon: gameIcon(g),
                              hit: judged && i == 4,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                // 공 그림자
                Positioned(
                  left: cx - 30 - 100 * near,
                  top: cy - 26 + 96 * near,
                  child: Transform.scale(
                    scaleY: 0.3,
                    child: Halo(Colors.black.withOpacity(0.55),
                        size: 60 * (1 + 0.3 * near), stop: 0.7),
                  ),
                ),
                // 공: 앞쪽 왼편에서 굴러와 가운데 칸에 멈춘다
                Positioned(
                  left: cx - ballSize / 2 - 100 * near,
                  top: cy - ballSize * 0.78 + 96 * near,
                  child: Transform.rotate(
                    angle: -6 * near,
                    child: Image.asset('assets/ball/ball.png',
                        width: ballSize, height: ballSize),
                  ),
                ),
                // 카메라 심판
                Positioned(
                  right: 0,
                  top: -14,
                  child: _pop(t, 0.0, 0.3, _CameraJudge(on: judged)),
                ),
                // 판정 배지
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Center(
                    child: _pop(
                      t,
                      0.72,
                      1,
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 7, 16, 7),
                        decoration: BoxDecoration(
                          color: C.win,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                                color: C.win.withOpacity(0.4), blurRadius: 18)
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Ic(Ic.check,
                                size: 15, color: const Color(0xFF062014)),
                            const SizedBox(width: 6),
                            Text('가운데 칸! 성공',
                                style: T.d(16, color: const Color(0xFF062014))),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
}

class _MatCell extends StatelessWidget {
  const _MatCell({required this.color, required this.icon, required this.hit});
  final Color color;
  final String icon;
  final bool hit;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
          border: hit ? Border.all(color: C.win, width: 4) : null,
        ),
        alignment: Alignment.center,
        child: Ic(icon, size: 26, color: Colors.white.withOpacity(0.9)),
      );
}

/// 위에서 매트를 보는 카메라 (휴대폰 모양).
class _CameraJudge extends StatelessWidget {
  const _CameraJudge({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => Surface(
        radius: 20,
        padding: const EdgeInsets.all(10),
        border: on ? C.win.withOpacity(0.6) : null,
        glow: on ? C.win : null,
        child: SizedBox(
          width: 74,
          height: 74,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 뷰파인더 모서리
              Positioned.fill(
                  child: CustomPaint(painter: _Corners(on ? C.win : C.muted))),
              ColorTile(
                color: on ? C.win : C.listen,
                icon: icCamera,
                size: 44,
              ),
            ],
          ),
        ),
      );
}

class _Corners extends CustomPainter {
  _Corners(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    const l = 12.0;
    final w = size.width, h = size.height;
    for (final (x, y, dx, dy) in [
      (0.0, 0.0, 1.0, 1.0),
      (w, 0.0, -1.0, 1.0),
      (0.0, h, 1.0, -1.0),
      (w, h, -1.0, -1.0),
    ]) {
      canvas.drawLine(Offset(x, y), Offset(x + dx * l, y), p);
      canvas.drawLine(Offset(x, y), Offset(x, y + dy * l), p);
    }
  }

  @override
  bool shouldRepaint(_Corners o) => o.color != color;
}
