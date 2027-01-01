import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ball/ball_link.dart';
import '../../protocol/messages.dart' show ImpactEvent, ShakeEvent;
import '../../services/app_state.dart';
import '../ball_stage.dart';
import '../home/home_tab.dart' show askText, cssAt;
import '../home/home_views.dart' show openAppSettings;
import '../icons.dart';
import '../system_states.dart';
import '../theme.dart';
import '../widgets.dart';
import 'talk_flow.dart';

/// 공이랑 이야기. 아이가 게임을 하자고 하면 그 말(String)을 돌려주며 닫힌다.
class TalkScreen extends StatefulWidget {
  const TalkScreen({super.key, this.flow});

  /// 시험·디자인 확인용. 주면 저절로 인사하지 않는다.
  final TalkFlow? flow;

  @override
  State<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends State<TalkScreen> with WidgetsBindingObserver {
  late final TalkFlow flow = widget.flow ?? TalkFlow();
  final _shakes = <BallLink, StreamSubscription<Object>>{};
  bool _awake = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    flow.addListener(_onFlow);
    app.balls.addListener(_watchBalls);
    _watchBalls();
    if (widget.flow == null && !app.demo) unawaited(flow.open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.balls.removeListener(_watchBalls);
    for (final s in _shakes.values) {
      s.cancel();
    }
    flow.removeListener(_onFlow);
    flow.dispose();
    _keepAwake(false);
    super.dispose();
  }

  /// 화면을 끄거나 다른 앱으로 가면 듣지 않는다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && flow.phase != TalkPhase.rest) {
      flow.rest();
    }
  }

  void _watchBalls() {
    for (final b in app.balls.connected) {
      _shakes[b] ??= b.events.listen((e) {
        if (e is ShakeEvent) flow.onShake();
        if (e is ImpactEvent) flow.onBump();
      });
    }
  }

  /// 이야기하는 동안에는 폰 화면이 저절로 꺼지지 않게 한다 (쉬는 중에는 평소대로).
  void _keepAwake(bool on) {
    if (_awake == on) return;
    _awake = on;
    unawaited(const MethodChannel('smartball/voice')
        .invokeMethod<void>('awake', on)
        .catchError((_) {})); // 아이폰이 아니면 없는 기능
  }

  void _onFlow() {
    _keepAwake(flow.phase != TalkPhase.rest);
    final game = flow.gameRequest;
    if (game == null || !mounted) return;
    flow
      ..removeListener(_onFlow)
      ..close(); // 게임 만들기의 빛·목소리와 겹치지 않게 먼저 끝낸다
    Navigator.of(context).pop(game);
  }

  /// 공이나 큰 버튼을 눌렀을 때.
  void _tap() {
    switch (flow.phase) {
      case TalkPhase.listening:
        flow.finishListening();
      case TalkPhase.thinking:
        break;
      case TalkPhase.rest || TalkPhase.speaking:
        unawaited(flow.listen());
    }
  }

  Future<void> _type() async {
    flow.rest();
    final text = await askText(context,
        title: '공한테 뭐라고 할까?', hint: '예) 수수께끼 내 줘', button: '말하기');
    if (text != null && mounted) await flow.ask(text);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        resizeToAvoidBottomInset: false,
        body: ListenableBuilder(
          listenable: Listenable.merge([flow, app.balls, app.settings]),
          builder: (context, _) => _body(context),
        ),
      );

  Widget _body(BuildContext context) {
    final p = flow.phase;
    final color = switch (p) {
      TalkPhase.listening => const Color(0xFF0F2A48),
      TalkPhase.thinking => const Color(0xFF2A1A4A),
      TalkPhase.speaking when flow.light != null =>
        Color.alphaBlend(flow.light!.withOpacity(0.20), C.bg),
      _ => C.top,
    };
    return StageBackground(
      color: color,
      center: cssAt(50, 34),
      edge: p == TalkPhase.listening ? C.listen : null,
      edgeWidth: 3,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, context.topPad(58), 16, 0),
            child: Row(
              children: [
                CircleButton(
                    icon: Ic.back,
                    onTap: () => Navigator.of(context).maybePop(),
                    semantics: '뒤로'),
                const SizedBox(width: 12),
                Expanded(child: Text('공이랑 이야기', style: T.d(22))),
                if (app.demo || app.talkingBall != null) _voicePill(),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  const Spacer(flex: 3),
                  Press(
                    onTap: _tap,
                    semantics: '공을 눌러서 말하기',
                    child: BallStage(
                      size: 190,
                      level: flow.level,
                      glow: p == TalkPhase.speaking ? flow.light : null,
                      mood: switch (p) {
                        TalkPhase.rest => BallMood.idle,
                        TalkPhase.listening => BallMood.listening,
                        TalkPhase.thinking => BallMood.thinking,
                        TalkPhase.speaking => BallMood.speaking,
                      },
                    ),
                  ),
                  const Spacer(flex: 2),
                  SizedBox(
                    height: 250,
                    child: flow.micOff ? _micCard() : _words(),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, context.bottomPad(52)),
            child: Row(
              children: [
                CircleButton(
                  icon: Ic.keyboard,
                  size: 56,
                  iconSize: 22,
                  fg: C.muted,
                  onTap: p == TalkPhase.thinking ? null : _type,
                  semantics: '글로 쓰기',
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: BigButton(
                    label: switch (p) {
                      TalkPhase.rest => '말하기',
                      TalkPhase.listening => '다 말했어',
                      TalkPhase.thinking => '생각하는 중…',
                      TalkPhase.speaking => '나도 말할래',
                    },
                    icon: p == TalkPhase.rest ? Ic.mic : null,
                    color: C.listen,
                    textColor: const Color(0xFF06121F),
                    height: 56,
                    fontSize: 20,
                    onTap: p == TalkPhase.thinking ? null : _tap,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 목소리가 나올 곳: 공 스피커는 작아서 시끄러운 곳에서는 폰이 낫다.
  Widget _voicePill() {
    final onBall = app.settings.ballVoice;
    return Semantics(
      button: true,
      label: onBall ? '목소리는 공에서. 폰으로 바꾸기' : '목소리는 폰에서. 공으로 바꾸기',
      excludeSemantics: true,
      child: Press(
        onTap: () => app.settings.setBallVoice(!onBall),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: C.glass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: C.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Ic(Ic.volume, size: 18, color: C.soft),
              const SizedBox(width: 7),
              Text(onBall ? '공 목소리' : '폰 목소리',
                  style: T.b(13.5, color: C.soft, weight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _words() {
    final p = flow.phase;
    final hearing = p == TalkPhase.listening;
    final small = switch (p) {
      TalkPhase.listening => '듣고 있어…',
      TalkPhase.thinking => '생각하고 있어…',
      _ => flow.lastChild == null ? '' : '나: ${flow.lastChild}',
    };
    final big = switch (p) {
      TalkPhase.listening => flow.heard.isEmpty ? '' : '“${flow.heard}”',
      TalkPhase.thinking => '“${flow.lastChild ?? ''}”',
      _ => flow.lastBall ?? '',
    };
    final size = big.length <= 36 ? 28.0 : (big.length <= 72 ? 23.0 : 19.0);
    return Column(
      children: [
        Text(small,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.b(14, color: hearing ? const Color(0xFF8CC9FF) : C.muted)),
        const SizedBox(height: 10),
        Flexible(
          child: SingleChildScrollView(
            child: Text(big,
                textAlign: TextAlign.center, style: T.d(size, height: 1.35)),
          ),
        ),
        if (p == TalkPhase.rest) ...[
          const SizedBox(height: 14),
          Text(
              app.balls.connected.any((b) => !b.isVirtual)
                  ? '공을 흔들거나 아래를 누르면 들을게'
                  : '아래를 누르면 들을게',
              style: T.b(14, color: C.speak)),
        ],
      ],
    );
  }

  Widget _micCard() => Align(
        alignment: Alignment.topCenter,
        child: IssueCard(
          icon: SysIc.micOff,
          color: C.listen,
          title: '마이크가 꺼져 있어',
          body: '내 말을 들으려면 마이크를 켜 줘.\n글자로 써도 괜찮아!',
          primary: '설정에서 마이크 켜기',
          onPrimary: () => openAppSettings(context),
          secondary: '글자로 쓰기',
          onSecondary: _type,
        ),
      );
}
