import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ball/ball_link.dart';
import '../ball/ball_sfx.dart';
import '../protocol/messages.dart';
import '../services/app_state.dart';
import '../services/repos.dart';
import 'ball_stage.dart';
import 'home/home_tab.dart' show cssAt;
import 'icons.dart';
import 'look.dart';
import 'onboarding/ball_name_screen.dart';
import 'onboarding/ready_screen.dart';
import 'profiles/nickname_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// 처음 화면으로 갈 때 부르는 것 (main이 껍데기로 바꿔 끼운다).
void Function(BuildContext context)? openShell;

/// 처음 연결 화면의 상태.
enum WelcomePhase {
  /// 블루투스가 꺼져 있음
  btOff,

  /// 블루투스 허락을 안 함
  denied,

  /// 공 찾는 중
  searching,

  /// 20초 넘게 못 찾음 (도움말)
  slow,

  /// 찾아서 연결하는 중
  connecting,

  /// 연결했는데 실패
  failed,

  /// 연결됨
  connected,
}

/// 15 처음 연결 (공 흔들어 깨우기) → 공 이름 → 내 이름 → 준비 끝.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, this.addBall = false, this.debugPhase});

  /// 공 탭에서 공을 하나 더 연결하러 왔으면 true (이름 짓고 뒤로).
  final bool addBall;

  /// 화면 확인용: 상태를 고정한다.
  @visibleForTesting
  final WelcomePhase? debugPhase;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

/// 다음 화면 (살짝 겹쳐 사라지기).
Route<void> _fade(WidgetBuilder b) => PageRouteBuilder<void>(
      pageBuilder: (ctx, __, ___) => b(ctx),
      transitionDuration: const Duration(milliseconds: 260),
      transitionsBuilder: (_, a, __, c) => FadeTransition(opacity: a, child: c),
    );

/// 공 다음 단계: 닉네임이 없으면 이름 정하기, 있으면 바로 준비 끝.
Future<void> _toKids(BuildContext context) async {
  final ps = await app.profiles.list().catchError((_) => <Profile>[]);
  if (!context.mounted) return;
  await Navigator.pushReplacement(
    context,
    _fade((ctx) => ps.isEmpty
        ? NicknameScreen(
            first: true,
            onDone: () => Navigator.pushReplacement(
                ctx, _fade((_) => const ReadyScreen())))
        : const ReadyScreen()),
  );
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final _rings = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2400))
    ..repeat();

  /// 들어오기 전에 이미 붙어 있던 진짜 공 자리. initState에서 바로 정한다:
  /// 늦게 정하면 방금 연결한 공까지 '원래 있던 공'이 되어 한 번 더 연결한다.
  late final Set<String> _before;
  bool _connecting = false;
  bool _looping = false;
  bool _slow = false;
  bool _failed = false;
  bool _btErr = false; // 마지막 찾기가 "블루투스를 켜 주세요"로 끝남
  bool _flashed = false;
  BluetoothAdapterState? _adapter;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    _before = {
      for (final l in app.balls.connected)
        if (!l.isVirtual) l.slot
    };
    app.balls.addListener(_onBalls);
    _startTimer();
    if (!app.demo && widget.debugPhase == null) {
      try {
        _adapterSub = FlutterBluePlus.adapterState.listen((s) {
          if (!mounted) return;
          final wasOn = _adapter == BluetoothAdapterState.on;
          setState(() => _adapter = s);
          if (s == BluetoothAdapterState.on && !wasOn) _retry();
        });
      } catch (_) {}
      unawaited(_loop());
    }
  }

  void _startTimer() {
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 20), () {
      if (mounted) setState(() => _slow = true);
    });
  }

  bool get _blocked =>
      _adapter == BluetoothAdapterState.off ||
      _adapter == BluetoothAdapterState.unauthorized;

  /// 찾을 때까지 계속 찾는다 (한 번에 8초).
  Future<void> _loop() async {
    if (_looping) return;
    _looping = true;
    while (mounted && _newBall == null) {
      if (!_blocked && !_connecting) await app.balls.scan();
      if (!mounted || _newBall != null) break;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    _looping = false;
  }

  /// 이번에 새로 붙은 진짜 공.
  BallLink? get _newBall {
    for (final l in app.balls.connected) {
      if (!l.isVirtual && !_before.contains(l.slot)) return l;
    }
    return null;
  }

  void _onBalls() {
    if (!mounted) return;
    final b = app.balls;
    if (!b.scanning) _btErr = b.error?.contains('블루투스를 켜') ?? false;
    final ball = _newBall;
    if (ball != null && !_flashed) {
      _flashed = true;
      _slowTimer?.cancel();
      // 공도 같이 반짝 + 손에 톡
      unawaited(ball.send(const PatCommand(BallPattern.ok)));
      unawaited(app.speech.effect(ball, Sfx.hello));
      if (app.settings.haptics) HapticFeedback.mediumImpact();
    }
    setState(() {});
    if (ball == null && !_connecting && b.scanResults.isNotEmpty) {
      _connecting = true;
      b.connect(b.scanResults.first).whenComplete(() {
        if (!mounted) return;
        _connecting = false;
        if (_newBall == null && (b.error?.startsWith('연결 실패') ?? false)) {
          _failed = true;
        }
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _rings.dispose();
    _slowTimer?.cancel();
    _adapterSub?.cancel();
    app.balls.removeListener(_onBalls);
    super.dispose();
  }

  WelcomePhase get _phase {
    if (widget.debugPhase case final p?) return p;
    if (_newBall != null) return WelcomePhase.connected;
    if (!app.demo) {
      if (_adapter == BluetoothAdapterState.unauthorized) {
        return WelcomePhase.denied;
      }
      if (_adapter == BluetoothAdapterState.off ||
          (_adapter != BluetoothAdapterState.on && _btErr)) {
        return WelcomePhase.btOff;
      }
      if (_connecting) return WelcomePhase.connecting;
      if (_failed) return WelcomePhase.failed;
      if (app.balls.scanResults.isNotEmpty) return WelcomePhase.connecting;
    }
    return _slow ? WelcomePhase.slow : WelcomePhase.searching;
  }

  /// 다시 찾기 (도움말 · 실패 · 블루투스 켠 뒤).
  void _retry() {
    setState(() {
      _slow = false;
      _failed = false;
    });
    _startTimer();
    if (!app.demo && widget.debugPhase == null) unawaited(_loop());
  }

  Future<void> _openSettings() async {
    try {
      await launchUrl(Uri.parse('app-settings:'));
    } catch (_) {}
  }

  /// 공을 찾았으면 이름 짓기로.
  void _next() {
    final ball = _newBall;
    final slot = ball?.slot ?? (widget.addBall ? 'B' : 'A');
    if (widget.addBall) {
      // 공 탭으로 돌아갈 땐 이름 화면이 스스로 닫힌다
      Navigator.pushReplacement(context,
          _fade((_) => BallNameScreen(ball: ball, slot: slot, first: true)));
      return;
    }
    Navigator.pushReplacement(
      context,
      _fade((ctx) => BallNameScreen(
          ball: ball, slot: slot, first: true, onDone: () => _toKids(ctx))),
    );
  }

  /// 공 없이: 가상 공을 켜고 이름 정하기로 (공 이름은 건너뜀).
  Future<void> _virtual() async {
    await app.settings.setVirtualBall(true);
    if (app.balls.connected.isEmpty) await app.balls.addVirtual('A');
    if (!mounted) return;
    await _toKids(context);
  }

  @override
  Widget build(BuildContext context) {
    final phase = _phase;
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      _rings.stop();
    } else if (!_rings.isAnimating) {
      _rings.repeat();
    }
    final short = MediaQuery.sizeOf(context).height < 760;
    final ballSize = short ? 150.0 : 176.0;

    final (title, sub) = switch (phase) {
      WelcomePhase.btOff => ('블루투스가 꺼져 있어', '공이랑 이야기하려면 블루투스가 필요해'),
      WelcomePhase.denied => ('블루투스를 허락해 줘', '공을 찾으려면 허락이 필요해'),
      WelcomePhase.searching => ('공을 흔들어서 깨워 줘!', '공이 하얗게 반짝이면 찾은 거야'),
      WelcomePhase.slow => ('공이 아직 안 보여', '괜찮아, 같이 다시 해 보자'),
      WelcomePhase.connecting => ('거의 다 됐어!', '공이랑 연결하는 중이야'),
      WelcomePhase.failed => ('연결이 잘 안 됐어', '공을 폰 가까이 두고 다시 해 보자'),
      WelcomePhase.connected => ('찾았어!', '공이 반짝였지? 이제 이름을 지어 주자'),
    };
    final accent = switch (phase) {
      WelcomePhase.btOff || WelcomePhase.denied => C.listen,
      WelcomePhase.slow || WelcomePhase.failed => C.speak,
      WelcomePhase.connecting => C.think,
      WelcomePhase.connected => C.win,
      WelcomePhase.searching => const Color(0xFFECF0FF),
    };
    final problem = phase == WelcomePhase.btOff ||
        phase == WelcomePhase.denied ||
        phase == WelcomePhase.slow ||
        phase == WelcomePhase.failed;

    final Widget primary = switch (phase) {
      WelcomePhase.connected => BigButton(
          label: '좋아, 다음!',
          color: C.win,
          textColor: const Color(0xFF062014),
          height: 58,
          fontSize: 21,
          onTap: _next),
      WelcomePhase.btOff || WelcomePhase.denied => BigButton(
          label: '설정 열기',
          color: C.listen,
          textColor: const Color(0xFF04172B),
          height: 58,
          fontSize: 21,
          onTap: _openSettings),
      WelcomePhase.slow || WelcomePhase.failed => BigButton(
          label: '다시 찾기',
          icon: Ic.redo,
          color: C.text,
          textColor: C.bg,
          height: 58,
          fontSize: 21,
          onTap: _retry),
      _ => BigButton(
          label: phase == WelcomePhase.connecting ? '연결하는 중' : '공을 찾고 있어',
          color: C.off,
          textColor: const Color(0xFF8C94A6),
          height: 58,
          fontSize: 21,
          onTap: null),
    };

    return Scaffold(
      body: StageBackground(
        color: const Color(0xFF1A2234),
        center: cssAt(50, 26),
        rx: 1.1,
        ry: 0.55,
        stop: 0.72,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              22, context.topPad(58), 22, context.bottomPad(34)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    if (widget.addBall)
                      CircleButton(
                          icon: Ic.back,
                          onTap: () => Navigator.maybePop(context),
                          semantics: '뒤로'),
                    const Spacer(),
                    Pill(
                      text: widget.addBall
                          ? (_before.isEmpty ? '공 연결' : '공 B 연결')
                          : '1 / 3  공 연결',
                      color: C.muted,
                      fontSize: 12,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: ballSize + 70,
                child: _BallArea(
                  phase: phase,
                  accent: accent,
                  size: ballSize,
                  rings: _rings,
                  still: still,
                ),
              ),
              const SizedBox(height: 6),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Column(
                  key: ValueKey(title),
                  children: [
                    Text(title, textAlign: TextAlign.center, style: T.d(31)),
                    const SizedBox(height: 6),
                    Text(sub,
                        textAlign: TextAlign.center,
                        style: T.b(15, color: C.muted)),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: problem
                        ? _HelpCard(
                            key: ValueKey(phase),
                            phase: phase,
                            onRetry: _retry,
                          )
                        : _Steps(
                            key: const ValueKey('steps'),
                            phase: phase,
                            name: _ballName(phase),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              primary,
              const SizedBox(height: 10),
              GhostButton(
                label: widget.addBall ? '나중에 할게' : '공 없이 가상 공으로 해 보기',
                height: 50,
                onTap: widget.addBall
                    ? () => Navigator.maybePop(context)
                    : _virtual,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _ballName(WelcomePhase phase) {
    final ball = _newBall;
    if (ball != null) return ball.name;
    final r = app.balls.scanResults;
    if (r.isNotEmpty) {
      final a = r.first.advertisementData.advName;
      return a.isNotEmpty ? a : r.first.device.platformName;
    }
    return widget.addBall ? 'SmartBall-B' : 'SmartBall-A';
  }
}

/// 공 + 뒤 빛 + 퍼지는 고리 + (찾으면) 반짝 · 큰 체크.
class _BallArea extends StatelessWidget {
  const _BallArea({
    required this.phase,
    required this.accent,
    required this.size,
    required this.rings,
    required this.still,
  });
  final WelcomePhase phase;
  final Color accent;
  final double size;
  final Animation<double> rings;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final done = phase == WelcomePhase.connected;
    final pulsing =
        phase == WelcomePhase.searching || phase == WelcomePhase.connecting;
    final mood = switch (phase) {
      WelcomePhase.connected => BallMood.win,
      WelcomePhase.connecting => BallMood.thinking,
      WelcomePhase.searching => BallMood.idle,
      _ => BallMood.still,
    };
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: Halo(accent.withOpacity(done ? 0.34 : 0.20),
              key: ValueKey(accent), size: size * 1.7, stop: 0.62),
        ),
        if (pulsing)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: rings,
                builder: (_, __) => CustomPaint(
                  painter: _RingsPainter(
                    t: still ? 0.35 : rings.value,
                    r0: size * 0.5,
                    spread: size * 0.38,
                    color: phase == WelcomePhase.connecting
                        ? C.think
                        : const Color(0xFFECF0FF),
                    count: still ? 1 : 3,
                  ),
                ),
              ),
            ),
          ),
        if (!pulsing && !done)
          SizedBox(
            width: size + 48,
            height: size + 48,
            child: DashedBox(
                color: accent.withOpacity(0.35),
                radius: 400,
                child: const SizedBox.expand()),
          ),
        BallStage(
            mood: mood,
            size: size,
            tilt: -14,
            decor: phase == WelcomePhase.connecting),
        // 찾으면 하얗게 번쩍
        if (done && !still)
          IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 1, end: 0),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => Opacity(
                opacity: v,
                child: Container(
                  width: size * (1.0 + 0.5 * (1 - v)),
                  height: size * (1.0 + 0.5 * (1 - v)),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [
                      Color(0xEEFFFFFF),
                      Color(0x00FFFFFF),
                    ], stops: [
                      0.2,
                      0.7
                    ]),
                  ),
                ),
              ),
            ),
          ),
        if (done)
          Positioned(
            right: 0,
            left: size * 0.62,
            bottom: 8,
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: still ? 1 : 0, end: 1),
                duration: const Duration(milliseconds: 520),
                curve: Curves.elasticOut,
                builder: (_, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: C.win,
                    border: Border.all(color: C.bg, width: 4),
                    boxShadow: [
                      BoxShadow(color: C.win.withOpacity(0.55), blurRadius: 24),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Ic(Ic.check, size: 30, color: const Color(0xFF062014)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 공 둘레로 퍼지며 사라지는 고리.
class _RingsPainter extends CustomPainter {
  _RingsPainter({
    required this.t,
    required this.r0,
    required this.spread,
    required this.color,
    required this.count,
  });
  final double t, r0, spread;
  final Color color;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (var i = 0; i < count; i++) {
      final k = (t + i / count) % 1.0;
      final a = math.pow(1 - k, 1.6).toDouble() * 0.42;
      canvas.drawCircle(
          c,
          r0 + spread * Curves.easeOut.transform(k),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = color.withOpacity(a));
    }
  }

  @override
  bool shouldRepaint(_RingsPainter o) => o.t != t || o.color != color;
}

enum _St { done, now, wait, bad }

/// 1 블루투스 · 2 공 찾기 · 3 공 이름.
class _Steps extends StatelessWidget {
  const _Steps({super.key, required this.phase, required this.name});
  final WelcomePhase phase;
  final String name;

  @override
  Widget build(BuildContext context) {
    final done = phase == WelcomePhase.connected;
    final find = done
        ? _St.done
        : phase == WelcomePhase.failed
            ? _St.bad
            : _St.now;
    return Surface(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        children: [
          const _StepRow(n: 1, st: _St.done, title: '블루투스 켜기'),
          const _Gap(),
          _StepRow(
            n: 2,
            st: find,
            title: done
                ? '공을 찾았어'
                : phase == WelcomePhase.connecting
                    ? '연결하는 중…'
                    : '공 찾는 중…',
            tag: name,
          ),
          const _Gap(),
          _StepRow(
            n: 3,
            st: done ? _St.now : _St.wait,
            title: '공 이름 짓기',
            sub: '나중에 바꿀 수 있어',
            spin: false,
          ),
        ],
      ),
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(width: 1.5, height: 12, color: C.line3),
        ),
      );
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.n,
    required this.st,
    required this.title,
    this.sub,
    this.tag,
    this.spin = true,
  });
  final int n;
  final _St st;
  final String title;
  final String? sub, tag;

  /// "지금" 단계에 도는 고리를 그릴지 (아니면 파란 숫자).
  final bool spin;

  @override
  Widget build(BuildContext context) {
    final Widget badge = switch (st) {
      _St.done => Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: C.win,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(color: C.win.withOpacity(0.4), blurRadius: 10)
            ],
          ),
          alignment: Alignment.center,
          child: Ic(Ic.check, size: 15, color: const Color(0xFF062014)),
        ),
      _St.now when spin =>
        const SizedBox(width: 30, height: 30, child: _Spin()),
      _St.now => Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: C.listen.withOpacity(0.16),
              border: Border.all(color: C.listen, width: 1.5)),
          alignment: Alignment.center,
          child: Text('$n', style: T.m(13, color: C.listen)),
        ),
      _St.bad => Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: C.speak.withOpacity(0.16),
              border: Border.all(color: C.speak, width: 1.5)),
          alignment: Alignment.center,
          child: Text('!', style: T.d(16, color: C.speak)),
        ),
      _St.wait => Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
              shape: BoxShape.circle, border: Border.all(color: C.dim)),
          alignment: Alignment.center,
          child: Text('$n', style: T.m(13, color: C.muted)),
        ),
    };
    final dim = st == _St.wait;
    return Row(
      children: [
        badge,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: T.b(15,
                      color: dim ? C.muted : C.text, weight: FontWeight.w500)),
              if (sub != null) Text(sub!, style: T.b(12, color: C.faint)),
            ],
          ),
        ),
        if (tag != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
                color: C.glass,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: C.line)),
            child: Text(tag!, style: T.m(11, color: C.muted)),
          ),
      ],
    );
  }
}

/// 블루투스 꺼짐 · 허락 안 함 · 오래 못 찾음 · 연결 실패 때 도움말.
class _HelpCard extends StatelessWidget {
  const _HelpCard({super.key, required this.phase, required this.onRetry});
  final WelcomePhase phase;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final bt = phase == WelcomePhase.btOff || phase == WelcomePhase.denied;
    final color = bt ? C.listen : C.speak;
    final (head, tips) = switch (phase) {
      WelcomePhase.btOff => (
          '블루투스를 켜 줘',
          [
            '설정 앱이나 제어 센터에서 블루투스를 켜 줘',
            '켜면 바로 다시 찾아 볼게',
          ]
        ),
      WelcomePhase.denied => (
          '블루투스를 써도 될까?',
          [
            '설정 열기를 누르고 블루투스를 켜 줘',
            '어른이랑 같이 하면 더 쉬워',
          ]
        ),
      WelcomePhase.failed => (
          '이렇게 해 볼래?',
          [
            '공을 폰 바로 옆에 둬 줘',
            '공을 세게 3번 흔들어 봐',
            '충전돼 있는지 확인해 줘',
          ]
        ),
      _ => (
          '이렇게 해 볼래?',
          [
            '공을 세게 3번 흔들어 봐',
            '충전돼 있는지 확인해 줘',
            '공을 폰 가까이 가져와 줘',
          ]
        ),
    };
    return Surface(
      tint: color,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ColorTile(
                  color: color,
                  icon: bt ? Ic.bluetooth : Ic.shake,
                  size: 40,
                  iconSize: 22),
              const SizedBox(width: 12),
              Expanded(child: Text(head, style: T.d(19))),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < tips.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.only(top: 1),
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: color.withOpacity(0.14)),
                    alignment: Alignment.center,
                    child: Text('${i + 1}', style: T.m(11, color: color)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(tips[i], style: T.b(15, height: 1.4))),
                ],
              ),
            ),
          if (bt) ...[
            const SizedBox(height: 4),
            GhostButton(
                label: '다시 확인하기',
                icon: Ic.redo,
                height: 44,
                fontSize: 14,
                onTap: onRetry),
          ],
        ],
      ),
    );
  }
}

class _Spin extends StatefulWidget {
  const _Spin();
  @override
  State<_Spin> createState() => _SpinState();
}

class _SpinState extends State<_Spin> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat();
  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) _t.stop();
    return RotationTransition(
      turns: _t,
      child: CustomPaint(painter: _ArcP()),
    );
  }
}

class _ArcP extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(1.5);
    canvas.drawCircle(
        r.center,
        r.width / 2,
        Paint()
          ..color = C.listen.withOpacity(0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
    canvas.drawArc(
        r,
        2.36,
        4.2,
        false,
        Paint()
          ..color = C.listen
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
