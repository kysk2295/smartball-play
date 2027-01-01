import 'dart:async';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../services/app_state.dart';
import '../ball_stage.dart';
import '../home/home_tab.dart' show cssAt;
import '../icons.dart';
import '../look.dart';
import '../theme.dart';
import '../welcome_screen.dart';
import '../widgets.dart';
import 'intro_screen.dart' show icCamera;

/// 권한 상태 (화면에 보이는 것만).
enum _Perm { notYet, granted, denied, later }

/// iOS가 묻기 전에 왜 필요한지 먼저 알려 주는 화면. 거절해도 막지 않는다.
class PermissionScreen extends StatefulWidget {
  const PermissionScreen({super.key});

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen> {
  _Perm _mic = _Perm.notYet;
  bool _asking = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    if (!app.demo) unawaited(_check());
  }

  /// 이미 허용했는지만 본다 (묻지 않음).
  Future<void> _check() async {
    try {
      final ok = await SpeechToText().hasPermission;
      if (mounted && ok) setState(() => _mic = _Perm.granted);
    } catch (_) {}
  }

  Future<void> _ask() async {
    if (_asking) return;
    // 이미 답했으면 그냥 다음으로
    if (_mic != _Perm.notYet || app.demo) return _go();
    setState(() => _asking = true);
    var ok = false;
    try {
      // 마이크 + 음성 인식 창이 한 번에 뜬다.
      // 공용 SpeechToText()로 초기화하면 voice_flow가 나중에 넘기는 onStatus/onError가
      // 무시되므로(한 번만 초기화됨) 따로 만든 것으로 묻기만 한다.
      // ignore: invalid_use_of_visible_for_testing_member
      ok = await SpeechToText.withMethodChannel().initialize();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _asking = false;
      _mic = ok ? _Perm.granted : _Perm.denied;
    });
    // 허용하면 바로 다음으로. 거절하면 안내를 보여 주고 버튼으로 넘어간다.
    if (ok) await _go();
  }

  Future<void> _go() async {
    if (_leaving) return;
    _leaving = true;
    await Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, __, ___) => const WelcomeScreen(),
      transitionsBuilder: (_, a, __, c) =>
          FadeTransition(opacity: a, child: c),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final denied = _mic == _Perm.denied;
    return Scaffold(
      body: StageBackground(
        color: const Color(0xFF1A2234),
        center: cssAt(50, 18),
        rx: 1.2,
        ry: 0.5,
        stop: 0.72,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              24, context.topPad(66), 24, context.bottomPad(24)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 공이 살짝 빛나며 부탁한다
              const Align(
                alignment: Alignment.centerLeft,
                child: BallStage(mood: BallMood.idle, size: 78, tilt: -12),
              ),
              const SizedBox(height: 16),
              Text('이것만 허락해 줘!', style: T.d(32, height: 1.2)),
              const SizedBox(height: 8),
              Text('공이랑 놀려면 폰이 몇 가지를 써야 해.\n어른이랑 같이 읽어 봐.',
                  style: T.b(15, color: C.muted, height: 1.5)),
              const SizedBox(height: 26),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Card(
                        color: C.listen,
                        icon: Ic.bluetooth,
                        title: '블루투스',
                        reason: '공을 찾아서 폰이랑 이어 줘',
                        when: '공 찾을 때 물어볼게',
                        state: _Perm.notYet,
                      ),
                      const SizedBox(height: 12),
                      _Card(
                        color: C.speak,
                        icon: Ic.mic,
                        title: '마이크와 음성 인식',
                        reason: '말로 게임 만들 때 목소리를 들어',
                        when: switch (_mic) {
                          _Perm.granted => '다 됐어!',
                          _Perm.denied => '설정에서 언제든 켤 수 있어',
                          _ => '지금 물어볼게',
                        },
                        state: _mic,
                      ),
                      const SizedBox(height: 12),
                      _Card(
                        color: C.win,
                        icon: icCamera,
                        title: '카메라',
                        reason: '매트 게임 할 때만 공을 봐',
                        when: '매트 게임 할 때 물어볼게',
                        state: _Perm.later,
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOut,
                        child: denied
                            ? const Padding(
                                padding: EdgeInsets.only(top: 16),
                                child: _Note(),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              BigButton(
                label: _mic == _Perm.notYet ? '허용하고 계속하기' : '계속하기',
                color: C.text,
                textColor: C.bg,
                height: 60,
                fontSize: 21,
                onTap: _asking ? null : _ask,
              ),
              const SizedBox(height: 6),
              Opacity(
                opacity: _mic == _Perm.notYet ? 1 : 0,
                child: IgnorePointer(
                  ignoring: _mic != _Perm.notYet,
                  child: Center(
                    child: Press(
                      onTap: _go,
                      semantics: '나중에 할게',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 12),
                        child: Text('나중에 할게',
                            style: T.b(15,
                                color: C.muted, weight: FontWeight.w500)),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.color,
    required this.icon,
    required this.title,
    required this.reason,
    required this.when,
    required this.state,
  });
  final Color color;
  final String icon, title, reason, when;
  final _Perm state;

  @override
  Widget build(BuildContext context) {
    final (label, fg, bg) = switch (state) {
      _Perm.granted => ('허용됨', C.win, C.win.withOpacity(0.14)),
      _Perm.denied => ('꺼짐', C.lose, C.lose.withOpacity(0.12)),
      _Perm.later => ('나중에', C.muted, C.glass),
      _Perm.notYet => ('아직', C.muted, C.glass),
    };
    return Semantics(
      label: '$title, $reason, $label',
      excludeSemantics: true,
      child: Surface(
        tint: color,
        tintSize: 0.6,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Row(
          children: [
            ColorTile(color: color, icon: icon, size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: T.d(19)),
                  const SizedBox(height: 3),
                  Text(reason,
                      style: T.b(13.5, color: C.soft, height: 1.35)),
                  const SizedBox(height: 2),
                  Text(when, style: T.b(12, color: C.faint)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: Container(
                key: ValueKey(state),
                padding: const EdgeInsets.fromLTRB(9, 5, 10, 5),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(20),
                  border: state == _Perm.granted || state == _Perm.denied
                      ? null
                      : Border.all(color: C.line),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (state == _Perm.granted) ...[
                      Ic(Ic.check, size: 12, color: fg),
                      const SizedBox(width: 4),
                    ],
                    Text(label,
                        style: T.b(12.5, color: fg, weight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 거절했을 때: 괜찮다고, 나중에 설정에서 켤 수 있다고.
class _Note extends StatelessWidget {
  const _Note();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: C.speak.withOpacity(0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: C.speak.withOpacity(0.25)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Ic(Ic.mic, size: 18, color: C.speak),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  '괜찮아! 말 대신 손으로 골라서 놀 수 있어.\n'
                  '말로 만들고 싶으면 나중에 설정 > SmartBall에서 마이크를 켜면 돼.',
                  style: T.b(13.5, color: C.soft, height: 1.45)),
            ),
          ],
        ),
      );
}
