import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/app_state.dart';
import '../ball_stage.dart' show precacheBall;
import '../look.dart';
import '../shell.dart';
import '../theme.dart';
import '../welcome_screen.dart';
import 'intro_screen.dart';

/// 실행 화면(LaunchScreen)과 같은 바탕색. 처음 프레임이 그대로 이어진다.
const splashBg = Color(0xFF0B0D13);

/// 공 그림(ball.png)은 가장자리에 빈칸이 있다: 900px 중 공은 806px.
const _ballFill = 806 / 900;

/// 앱을 켜면 처음 보이는 화면. 설정을 읽고 소개 · 처음 연결 · 홈 중 하나로 간다.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  /// 설정을 보고 다음 화면을 고른다.
  static Widget next() {
    if (!app.settings.introDone) return const IntroScreen();
    if (!app.settings.welcomeDone) return const WelcomeScreen();
    return const AppShell();
  }

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));
  bool _started = false;
  bool _gone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final still = MediaQuery.of(context).disableAnimations;
    if (still) {
      // 움직임 줄이기: 다 된 모습으로 잠깐만
      _t.value = 1;
      unawaited(_go(const Duration(milliseconds: 700)));
    } else {
      _t.forward();
      unawaited(_go(const Duration(milliseconds: 1500)));
    }
  }

  Future<void> _go(Duration wait) async {
    // 기다리는 동안 공 돌림판 사진을 미리 읽어 둔다 (오래 걸리면 안 기다림)
    final ready = app.demo
        ? Future<void>.value()
        : precacheBall(context)
            .timeout(const Duration(milliseconds: 2500), onTimeout: () {})
            .catchError((Object _) {});
    await Future.wait([Future<void>.delayed(wait), ready]);
    if (!mounted || _gone) return;
    _gone = true;
    await Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 450),
      pageBuilder: (_, __, ___) => SplashScreen.next(),
      transitionsBuilder: (_, a, __, c) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: c),
    ));
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  // 0~1 구간 [a, b] 안에서만 움직이는 값
  double _seg(double a, double b, Curve c) =>
      c.transform(((_t.value - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: splashBg,
      body: AnimatedBuilder(
        animation: _t,
        builder: (context, _) {
          final size = MediaQuery.sizeOf(context);
          final rise = _seg(0.0, 0.55, Curves.easeOutBack);
          final glow = _seg(0.12, 0.6, Curves.easeOut);
          final word = _seg(0.32, 0.78, Curves.easeOutCubic);
          final tag = _seg(0.48, 0.92, Curves.easeOutCubic);
          // 실행 화면과 같은 자리(가운데, 120pt)에서 시작해 위로 올라가며 커진다
          final ball = _lerp(120, 168, rise);
          final img = ball / _ballFill;
          final cy = size.height / 2 - _lerp(0, 78, rise);
          // 올라가는 동안 살짝 둥실 (끝에서 0으로 멈춘다)
          final bob = 3 * math.sin(_t.value * math.pi * 2) * glow;

          return Stack(
            children: [
              // 바탕 빛: 실행 화면의 단색에서 무대 색으로 번진다
              Positioned.fill(
                child: Opacity(
                  opacity: glow,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0, (cy / size.height) * 2 - 1),
                        radius: 0.95,
                        colors: const [Color(0xFF1A2234), splashBg],
                        stops: const [0, 1],
                      ),
                    ),
                  ),
                ),
              ),
              // 공 뒤 푸른 빛
              Positioned(
                left: size.width / 2 - ball * 1.35,
                top: cy - ball * 1.35 + bob,
                child: Opacity(
                  opacity: glow,
                  child: Halo(C.listen.withOpacity(0.42),
                      size: ball * 2.7, stop: 0.6),
                ),
              ),
              // 공 가까이 하얀 빛
              Positioned(
                left: size.width / 2 - ball * 0.8,
                top: cy - ball * 0.8 + bob,
                child: Opacity(
                  opacity: glow,
                  child: Halo(const Color(0xFFECF0FF).withOpacity(0.16),
                      size: ball * 1.6, stop: 0.7),
                ),
              ),
              // 바닥 그림자 (납작한 원)
              Positioned(
                left: size.width / 2 - ball * 0.55,
                top: cy + ball * 0.56 - ball * 0.55,
                child: Opacity(
                  opacity: glow * (1 - bob.abs() / 12),
                  child: Transform.scale(
                    scaleY: 0.16,
                    child: Halo(Colors.black.withOpacity(0.75),
                        size: ball * 1.1, stop: 0.7),
                  ),
                ),
              ),
              Positioned(
                left: size.width / 2 - img / 2,
                top: cy - img / 2 + bob,
                child: Image.asset('assets/ball/ball.png',
                    width: img,
                    height: img,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium),
              ),
              // 글자: 공 아래에서 떠오른다
              Positioned(
                left: 24,
                right: 24,
                top: cy + ball * 0.5 + 44,
                child: Column(
                  children: [
                    Opacity(
                      opacity: word,
                      child: Transform.translate(
                        offset: Offset(0, 14 * (1 - word)),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text('SmartBall', style: T.d(44, height: 1.1)),
                            const SizedBox(width: 8),
                            Text('Play',
                                style: T.d(24, color: C.speak, height: 1.1)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Opacity(
                      opacity: tag,
                      child: Transform.translate(
                        offset: Offset(0, 10 * (1 - tag)),
                        child: Text('말하면 게임이 되는 공',
                            textAlign: TextAlign.center,
                            style: T.b(16, color: C.muted)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;
