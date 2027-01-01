import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../game/rule.dart';
import '../../game/rule_changes.dart';
import '../../protocol/messages.dart' show BallPower;
import '../../services/app_state.dart';
import '../../services/remote_repos.dart';
import '../../services/repos.dart';
import '../ball_stage.dart';
import '../icons.dart';
import '../look.dart';
import '../theme.dart';
import '../widgets.dart';
import '../system_states.dart';
import '../welcome_screen.dart';
import 'voice_flow.dart';

/// 01 홈 · 대기.
class MainView extends StatelessWidget {
  const MainView({
    super.key,
    required this.flow,
    required this.onBallTab,
    required this.onGamesTab,
    required this.onType,
    required this.onTalk,
  });

  final VoiceFlow flow;
  final VoidCallback onBallTab, onGamesTab, onType, onTalk;

  static const suggestions = ['폭탄 돌리기 하자', '얼음 땡 셋이서', '과녁 맞히기'];

  /// 예시 문장 앞 작은 게임 아이콘.
  static const _suggestTypes = [
    GameType.bombPass,
    GameType.freeze,
    GameType.targetRoll
  ];

  @override
  Widget build(BuildContext context) {
    // 데모(시뮬레이터)에서는 공 A가 있는 척. 테스트는 실제 공 상태를 볼 수 있다.
    final fake = app.demo && !SysDebug.realBalls;
    final connected = app.balls.connected;
    final a = connected.where((l) => l.slot == 'A').firstOrNull;
    final b = connected.where((l) => l.slot == 'B').firstOrNull;
    final first = a ?? connected.firstOrNull;
    final notice = flow.notice;
    final issue = flow.issue;
    final btOff = (app.balls.error ?? '').contains('블루투스');
    final banner = issue == null && NetWatch.showBanner;
    // 카드·띠가 있으면 공 무대를 조금 줄인다
    final compact = issue != null;
    final stageScale = compact ? 0.72 : (banner ? 0.86 : 1.0);
    final Color? steer = issue == FlowIssue.offline
        ? C.speak
        : flow.quotaOut
            ? C.think
            : null;

    final Widget left;
    if (fake) {
      final name = app.settings.ballNameOf(slot: 'A') ?? '공 A';
      left = _BallPill(
          label: name,
          semantics: '$name 연결됨',
          on: true,
          battery: 82,
          onTap: onBallTab);
    } else if (first != null) {
      final name = app.ballLabel(first);
      left = _BallPill(
        label: first.isVirtual ? '$name 가상' : name,
        semantics: '$name 연결됨',
        on: true,
        battery: first.isVirtual ? null : first.status?.battery,
        charging: first.status?.power == BallPower.charging,
        onTap: onBallTab,
      );
    } else if (app.balls.rejoining.firstOrNull case final l? when !btOff) {
      final name = app.ballLabel(l);
      left = _BallPill(
        label: '$name 연결하는 중…',
        semantics: '$name 연결하는 중',
        on: false,
        onTap: onBallTab,
      );
    } else {
      left = _FindBallPill(btOff: btOff, onTap: () => openConnect(context));
    }

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, context.topPad(58), 20, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              left,
              if (b != null && first != b)
                _BallPill(
                  label: app.ballLabel(b),
                  semantics: '${app.ballLabel(b)} 연결됨',
                  on: true,
                  battery: b.isVirtual ? null : b.status?.battery,
                  charging: b.status?.power == BallPower.charging,
                  onTap: onBallTab,
                )
              else if (fake || first != null)
                Pill(
                  text: '+ 공 B',
                  color: C.muted,
                  dashed: true,
                  minHeight: 44,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
                  onTap: () => openConnect(context),
                ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: banner
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: OfflineBanner(
                    busy: NetWatch.busy.value,
                    serverOnly: NetWatch.serverOnly.value,
                    onRetry: NetWatch.check,
                    onClose: NetWatch.dismiss,
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: LayoutBuilder(
              builder: (context, room) => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Press(
                    onTap: () => flow.startListening(),
                    semantics: '공을 눌러서 말하기',
                    child: _HomeStage(
                        scale: compact
                            ? stageScale
                            // 글과 버튼(약 290)을 다 놓고 남는 만큼만
                            : math.min(stageScale,
                                math.max(0.5, (room.maxHeight - 290) / 320))),
                  ),
                  Text('공을 눌러서 말해 봐!',
                      style: T.d(compact ? 30 : 34, height: 1.15),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 6),
                  if (issue != null) ...[
                    const SizedBox(height: 8),
                    _issueCard(context, issue),
                  ] else ...[
                    if (notice != null)
                      Text(notice,
                          textAlign: TextAlign.center,
                          style: T.b(15, color: C.speak, height: 1.45))
                    else if (flow.quotaOut)
                      Text('오늘 만들기는 다 썼어. 내일 또 만들 수 있어',
                          textAlign: TextAlign.center,
                          style: T.b(15, color: C.speak, height: 1.45))
                    else
                      const _Greeting(),
                    const SizedBox(height: 18),
                    if (flow.quotaOut)
                      _SuggestChip(
                        text: '기본 게임 고르기',
                        type: GameType.shakeCount,
                        onTap: onGamesTab,
                      )
                    else
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (i, s) in suggestions.indexed)
                            _SuggestChip(
                              text: s,
                              type: _suggestTypes[i],
                              onTap: () => flow.generate(s),
                            ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    _TalkChip(onTap: onTalk),
                  ],
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleButton(
                icon: Ic.keyboard,
                size: 52,
                iconSize: 22,
                bg: const Color(0x0DFFFFFF),
                fg: flow.suggestTyping || issue == FlowIssue.mic
                    ? C.speak
                    : C.muted,
                border: flow.suggestTyping || issue == FlowIssue.mic
                    ? C.speak
                    : C.line,
                onTap: flow.quotaOut
                    ? () => flow.showIssue(FlowIssue.quota)
                    : onType,
                semantics: '글로 쓰기',
              ),
              const SizedBox(width: 28),
              Press(
                onTap: () => flow.startListening(),
                semantics: flow.quotaOut ? '오늘 만들기는 다 썼어' : '말하기',
                child: Opacity(
                  opacity: flow.quotaOut ? 0.4 : 1,
                  child: const _MicButton(),
                ),
              ),
              const SizedBox(width: 28),
              CircleButton(
                icon: Ic.grid,
                size: 52,
                iconSize: 22,
                bg: const Color(0x0DFFFFFF),
                // 기본 게임으로 가라고 살짝 빛낸다
                fg: steer ?? C.muted,
                border: steer ?? C.line,
                onTap: onGamesTab,
                semantics: '기본 게임 보기',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _issueCard(BuildContext context, FlowIssue issue) => switch (issue) {
        FlowIssue.offline => IssueCard(
            icon: NetWatch.serverOnly.value ? SysIc.serverOff : SysIc.wifiOff,
            color: C.speak,
            title: NetWatch.serverOnly.value ? '게임 서버가 쉬고 있어' : '인터넷이 안 돼',
            body: NetWatch.serverOnly.value
                ? '인터넷은 잘 돼. 조금 뒤에 다시 해 봐.\n기본 게임은 지금 바로 할 수 있어!'
                : '새 게임은 인터넷이 있어야 만들 수 있어.\n기본 게임은 지금 바로 할 수 있어!',
            primary: '기본 게임 고르기',
            onPrimary: () {
              flow.clearIssue();
              onGamesTab();
            },
            secondary: '다시 해 보기',
            onSecondary: flow.retry,
            onClose: flow.clearIssue,
          ),
        FlowIssue.quota => IssueCard(
            icon: SysIc.moon,
            color: C.think,
            title: '오늘 만들기는 다 썼어',
            body: '내일 또 만들 수 있어.\n오늘은 기본 게임이나 내 게임으로 놀자!',
            primary: '기본 게임 고르기',
            onPrimary: () {
              flow.clearIssue();
              onGamesTab();
            },
            secondary: '내 게임',
            onSecondary: () {
              flow.clearIssue();
              onGamesTab();
            },
            onClose: flow.clearIssue,
          ),
        FlowIssue.mic => IssueCard(
            icon: SysIc.micOff,
            color: C.listen,
            title: '마이크가 꺼져 있어',
            body: '내 말을 들으려면 마이크를 켜 줘.\n글자로 써도 괜찮아!',
            primary: '설정에서 마이크 켜기',
            onPrimary: () => openAppSettings(context),
            secondary: '글자로 쓰기',
            onSecondary: () {
              flow.clearIssue();
              onType();
            },
            onClose: flow.clearIssue,
          ),
      };
}

/// 공 연결하기 화면 열기.
void openConnect(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const WelcomeScreen(addBall: true)));

/// 이 앱의 설정 화면 (마이크·음성 인식 허락).
Future<void> openAppSettings(BuildContext context) async {
  final ok =
      await launchUrl(Uri.parse('app-settings:')).catchError((_) => false);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('설정 앱 → SmartBall에서 마이크를 켜 줘')));
  }
}

/// 공이 없을 때: 흐린 공 + "공 찾기".
class _FindBallPill extends StatelessWidget {
  const _FindBallPill({required this.onTap, this.btOff = false});
  final VoidCallback onTap;
  final bool btOff;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: btOff ? '블루투스가 꺼져 있어. 공 찾기' : '공이 연결 안 됨. 공 찾기',
        excludeSemantics: true,
        child: Press(
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.fromLTRB(7, 0, 14, 0),
            decoration: BoxDecoration(
              color: C.listen.withOpacity(0.10),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: C.listen.withOpacity(0.38)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DimBall(
                  opacity: 0.5,
                  child: Image.asset('assets/ball/ball.png',
                      width: 28,
                      height: 28,
                      filterQuality: FilterQuality.medium),
                ),
                const SizedBox(width: 8),
                Text(btOff ? '블루투스 켜고 공 찾기' : '공 찾기',
                    style: T.b(13.5,
                        color: const Color(0xFFBFE3FF),
                        weight: FontWeight.w500)),
                const SizedBox(width: 6),
                Ic(Ic.bluetooth, size: 15, color: C.listen),
              ],
            ),
          ),
        ),
      );
}

/// 연결된 공: 작은 공 사진 + 이름 + 빛나는 점 + 배터리.
class _BallPill extends StatelessWidget {
  const _BallPill({
    required this.label,
    required this.semantics,
    required this.on,
    required this.onTap,
    this.battery,
    this.charging = false,
  });
  final String label, semantics;
  final bool on;
  final int? battery;
  final bool charging;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: [
          semantics,
          if (battery != null) '배터리 $battery%',
          if (charging) '충전 중',
        ].join(', '),
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 44,
            padding: const EdgeInsets.fromLTRB(7, 0, 14, 0),
            decoration: BoxDecoration(
              color: const Color(0x0DFFFFFF),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: C.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: on ? 1 : 0.45,
                  child: Image.asset('assets/ball/ball.png',
                      width: 28,
                      height: 28,
                      filterQuality: FilterQuality.medium),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: on ? 96 : 190),
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.b(13,
                          color: on ? C.text : C.muted,
                          weight: FontWeight.w500)),
                ),
                if (on) ...[
                  const SizedBox(width: 8),
                  const Led(C.win),
                ],
                if (on && battery != null) ...[
                  const SizedBox(width: 8),
                  if (charging) const Icon(Icons.bolt, size: 16, color: C.win),
                  Text('$battery%',
                      style: T.m(13,
                          color: charging
                              ? C.win
                              : battery! <= 20
                                  ? C.lose
                                  : C.text)),
                ],
              ],
            ),
          ),
        ),
      );
}

/// 공 무대: 빛무리 + 점선 궤도 + 둥실거리는 공 + 바닥 그림자.
class _HomeStage extends StatefulWidget {
  const _HomeStage({this.scale = 1});

  /// 안내 카드·띠가 있을 때 조금 작게.
  final double scale;
  @override
  State<_HomeStage> createState() => _HomeStageState();
}

class _HomeStageState extends State<_HomeStage>
    with SingleTickerProviderStateMixin {
  late final _t =
      AnimationController(vsync: this, duration: const Duration(seconds: 4))
        ..repeat();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k0 = widget.scale;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      height: 320 * k0,
      child: Transform.scale(
        scale: k0,
        child: _stage(),
      ),
    );
  }

  Widget _stage() {
    return OverflowBox(
      maxHeight: 320,
      minHeight: 320,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          // CSS circle 그라디언트는 모서리까지가 100% → 원 반지름 기준 0.62×√2
          const Halo(Color(0x33A0BEFF), size: 300, stop: 0.88),
          const SizedBox(
            width: 268,
            height: 268,
            child: CustomPaint(painter: _DashedRing(Color(0x24ECF0FF))),
          ),
          AnimatedBuilder(
            animation: _t,
            builder: (context, child) {
              // 0 → 1 → 0, 4초에 한 번
              final k = 0.5 - 0.5 * math.cos(_t.value * 2 * math.pi);
              return Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    bottom: 20,
                    child: Transform.scale(
                      scale: 1 - 0.08 * k,
                      child: Container(
                        width: 150,
                        height: 18,
                        decoration: BoxDecoration(
                          borderRadius:
                              const BorderRadius.all(Radius.elliptical(75, 9)),
                          gradient: RadialGradient(colors: [
                            Colors.black.withOpacity(0.7 - 0.15 * k),
                            Colors.black.withOpacity(0),
                          ], stops: const [
                            0,
                            0.7
                          ]),
                        ),
                      ),
                    ),
                  ),
                  Transform.translate(offset: Offset(0, -6 * k), child: child),
                ],
              );
            },
            child:
                const BallStage(mood: BallMood.idle, size: 220, decor: false),
          ),
        ],
      ),
    );
  }
}

/// 얇은 점선 원.
class _DashedRing extends CustomPainter {
  const _DashedRing(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 - 0.5;
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const dash = 4.0, gap = 4.0;
    final n = (2 * math.pi * r / (dash + gap)).floor();
    final step = 2 * math.pi / n;
    final sweep = step * dash / (dash + gap);
    for (var i = 0; i < n; i++) {
      canvas.drawArc(
          Rect.fromCircle(center: c, radius: r), i * step, sweep, false, p);
    }
  }

  @override
  bool shouldRepaint(_DashedRing o) => o.color != color;
}

/// 인사말: 닉네임이 하나뿐이면 이름을 불러 준다.
class _Greeting extends StatefulWidget {
  const _Greeting();
  @override
  State<_Greeting> createState() => _GreetingState();
}

class _GreetingState extends State<_Greeting> {
  String? _name;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = app.profiles;
    // 서버를 기다리지 않게 캐시부터
    final ps =
        await (repo is SyncedProfilesRepo ? repo.cache.list() : repo.list())
            .catchError((_) => <Profile>[]);
    if (!mounted || ps.length != 1) return;
    setState(() => _name = ps.first.nickname);
  }

  /// 받침이 있으면 "아", 없으면 "야".
  static String _call(String n) {
    final last = n.runes.isEmpty ? 0 : n.runes.last;
    if (last < 0xAC00 || last > 0xD7A3) return '$n,';
    return (last - 0xAC00) % 28 == 0 ? '$n야,' : '$n아,';
  }

  @override
  Widget build(BuildContext context) {
    final n = _name;
    return Text(
      n == null ? '어떤 놀이 하고 싶어?' : '${_call(n)} 오늘은 뭐 하고 놀까?',
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: T.b(15, color: C.muted),
    );
  }
}

/// 예시 문장: 앞에 그 게임 색 아이콘 타일.
class _SuggestChip extends StatelessWidget {
  const _SuggestChip(
      {required this.text, required this.type, required this.onTap});
  final String text;
  final GameType type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        semantics: text,
        child: Container(
          height: 44,
          padding: const EdgeInsets.fromLTRB(9, 0, 14, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x12FFFFFF), Color(0x08FFFFFF)],
            ),
            border: Border.all(color: C.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GameIcon(type, size: 24, radius: 8, iconSize: 14),
              const SizedBox(width: 8),
              Text(text, style: T.b(14, weight: FontWeight.w500)),
            ],
          ),
        ),
      );
}

/// "공이랑 이야기하기": 게임 말고 그냥 이야기.
class _TalkChip extends StatelessWidget {
  const _TalkChip({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        semantics: '공이랑 이야기하기',
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: C.speak.withOpacity(0.12),
            border: Border.all(color: C.speak.withOpacity(0.45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Ic(Ic.talk, size: 20, color: C.speak),
              const SizedBox(width: 9),
              Text('공이랑 이야기하기',
                  style: T.b(15, color: C.speak, weight: FontWeight.w500)),
            ],
          ),
        ),
      );
}

/// 큰 마이크 버튼: 파란 공 모양 + 안쪽 빛 + 옅은 테 + 바깥 빛.
class _MicButton extends StatelessWidget {
  const _MicButton();

  @override
  Widget build(BuildContext context) => Container(
        width: 84,
        height: 84,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            center: Alignment(-0.2, -0.4),
            radius: 0.95,
            colors: [Color(0xFF8FD0FF), Color(0xFF2F8FE8)],
            stops: [0, 0.7],
          ),
          boxShadow: [
            BoxShadow(color: C.listen.withOpacity(0.5), blurRadius: 40),
            BoxShadow(color: C.listen.withOpacity(0.12), spreadRadius: 8),
          ],
        ),
        child: CustomPaint(
          painter: const _InnerLight(),
          child: Center(child: Ic(Ic.mic, size: 32, color: Colors.white)),
        ),
      );
}

/// 위쪽 흰 빛, 아래쪽 어두운 테 (inset shadow 흉내).
class _InnerLight extends CustomPainter {
  const _InnerLight();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipPath(Path()..addOval(rect));
    // 아래 어두운 테: 4px 아래로 민 원의 바깥
    canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addOval(rect),
            Path()..addOval(rect.translate(0, -4))),
        Paint()..color = const Color(0x59002864));
    // 위 흰 빛: 2px
    canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addOval(rect),
            Path()..addOval(rect.translate(0, 2))),
        Paint()..color = const Color(0x66FFFFFF));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InnerLight o) => false;
}

/// 02 듣기.
class ListenView extends StatelessWidget {
  const ListenView({super.key, required this.flow});
  final VoiceFlow flow;

  @override
  Widget build(BuildContext context) {
    final words = flow.heard.trim();
    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: EdgeInsets.only(top: context.topPad(64)),
              child: Center(
                child: Pill(
                  text: flow.editing ? '어떻게 바꿀지 말해 줘' : '손에 든 공도 파랗게 빛나는 중',
                  dot: C.listen,
                  color: const Color(0xFFBFE3FF),
                  bg: C.listen.withOpacity(0.12),
                  border: C.listen.withOpacity(0.35),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    BallStage(mood: BallMood.listening, level: flow.level),
                    const SizedBox(height: 28),
                    _LevelBars(level: flow.level),
                    const SizedBox(height: 28),
                    Text('듣고 있어…',
                        style: T.b(13, color: const Color(0xFF8CC9FF))),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 74,
                      child: Text(
                        words.isEmpty ? '' : '“$words”',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: T.d(30, height: 1.25),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, context.bottomPad(52)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircleButton(
                    icon: Ic.close,
                    size: 56,
                    iconSize: 22,
                    fg: C.muted,
                    onTap: flow.cancelListening,
                    semantics: '취소',
                  ),
                  const SizedBox(width: 14),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: SizedBox(
                      width: 220,
                      child: BigButton(
                        label: '다 말했어',
                        color: C.listen,
                        textColor: const Color(0xFF06121F),
                        height: 56,
                        fontSize: 20,
                        onTap: flow.finishListening,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: context.bottomPad(22),
          child: Text('1.5초 조용하면 저절로 끝나요',
              textAlign: TextAlign.center, style: T.b(12, color: C.muted)),
        ),
      ],
    );
  }
}

/// 마이크 크기에 반응하는 막대 9개.
class _LevelBars extends StatefulWidget {
  const _LevelBars({required this.level});
  final ValueNotifier<double> level;

  @override
  State<_LevelBars> createState() => _LevelBarsState();
}

class _LevelBarsState extends State<_LevelBars>
    with SingleTickerProviderStateMixin {
  late final _t =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))
        ..repeat();
  static const _base = [12.0, 26, 38, 22, 32, 16, 28, 10, 20];

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([_t, widget.level]),
        builder: (context, _) {
          final lv = widget.level.value;
          final ph = _t.value * 2 * math.pi;
          return SizedBox(
            height: 40,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < _base.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Container(
                    width: 4,
                    height: (_base[i] *
                            (0.55 +
                                0.25 * math.sin(ph + i * 0.9).abs() +
                                0.6 * lv))
                        .clamp(4.0, 40.0),
                    decoration: BoxDecoration(
                        color: C.listen,
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: [
                          BoxShadow(
                              color: C.listen.withOpacity(0.45), blurRadius: 8)
                        ]),
                  ),
                ],
              ],
            ),
          );
        },
      );
}

/// 03 생각.
class ThinkView extends StatelessWidget {
  const ThinkView({super.key, required this.flow});
  final VoiceFlow flow;

  @override
  Widget build(BuildContext context) {
    final heard = flow.heard.trim();
    Widget step(int i, String text) {
      final done = flow.thinkStep > i;
      final now = flow.thinkStep == i;
      return Row(
        children: [
          if (done)
            Container(
              width: 26,
              height: 26,
              decoration:
                  const BoxDecoration(color: C.win, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: Ic(Ic.check, size: 16, color: const Color(0xFF062014)),
            )
          else if (now)
            const _Spinner()
          else
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: C.dim, width: 2)),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.b(15, color: done || now ? C.text : C.muted)),
          ),
        ],
      );
    }

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.only(top: context.topPad(64)),
          child: Center(
            child: Pill(
              text: '공이 보라색으로 빙글빙글',
              dot: C.think,
              color: const Color(0xFFE1D2FF),
              bg: C.think.withOpacity(0.12),
              border: C.think.withOpacity(0.35),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const BallStage(mood: BallMood.thinking, tilt: 24),
                const SizedBox(height: 30),
                Text('음… 재밌겠다!', style: T.d(32)),
                const SizedBox(height: 22),
                Surface(
                  tint: C.think,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Column(
                    children: [
                      step(0,
                          heard.isEmpty ? '알아들었어' : '“${_short(heard)}” 알아들었어'),
                      const SizedBox(height: 12),
                      step(1, flow.editing ? '규칙 고치는 중…' : '규칙 만드는 중…'),
                      const SizedBox(height: 12),
                      step(2, '공이 판정할 수 있는지 확인'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, context.bottomPad(52)),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextLink('보통 3초 안에 끝나요', color: C.muted, size: 14, onTap: null),
              QuotaNote(),
            ],
          ),
        ),
      ],
    );
  }

  static String _short(String s) =>
      s.length > 14 ? '${s.substring(0, 13)}…' : s;
}

class _Spinner extends StatefulWidget {
  const _Spinner();
  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner>
    with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat();
  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
        turns: _t,
        child: CustomPaint(size: const Size(26, 26), painter: _SpinPainter()),
      );
}

class _SpinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = C.think
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawArc((Offset.zero & size).deflate(1.5),
        math.pi * 0.75 + math.pi / 2, math.pi * 1.5, false, p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 04 게임 소개 · 말로 고치기.
class CardView extends StatelessWidget {
  const CardView(
      {super.key, required this.flow, required this.onStart, this.onGames});
  final VoiceFlow flow;
  final VoidCallback onStart;

  /// 게임 탭으로 (오늘 만들기를 다 썼거나 인터넷이 없을 때).
  final VoidCallback? onGames;

  static String iconFor(GameType t) => gameIcon(t);

  @override
  Widget build(BuildContext context) {
    final r = flow.rule!;
    final g = gameColor(r.type);
    Widget stat(String k, String v) => Expanded(
          child: Surface(
            radius: 16,
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(k, style: T.b(11.5, color: C.muted)),
                const SizedBox(height: 2),
                Text.rich(monoMix(v, 20), maxLines: 1),
              ],
            ),
          ),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, context.topPad(58), 20, context.bottomPad(34)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 공이 소개 말을 한다 (누르면 다시 말해 줌)
          Row(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: app.speech.speaking,
                builder: (_, speaking, __) => BallStage(
                  mood: speaking ? BallMood.speaking : BallMood.still,
                  glow: C.speak,
                  size: 52,
                  decor: false,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: () => app.speech.say(r.texts.intro),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0x0DFFFFFF),
                      border: Border.all(color: C.line),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(18),
                        topRight: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                        bottomLeft: Radius.circular(4),
                      ),
                    ),
                    child: Text(r.texts.intro, style: T.d(16, height: 1.35)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CircleButton(
                icon: Ic.close,
                size: 38,
                iconSize: 16,
                fg: C.muted,
                onTap: flow.backHome,
                semantics: '홈으로',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      GameIcon(r.type, size: 72, radius: 24, iconSize: 38),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                '${r.type.label} · ${r.isVision ? '매트로' : '공만으로'}',
                                style: T.b(13, color: C.muted)),
                            const SizedBox(height: 4),
                            Text(r.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: T.d(32, height: 1.15)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      stat('사람', '${r.players.count}명'),
                      const SizedBox(width: 8),
                      stat('공', '${r.players.balls}개'),
                      const SizedBox(width: 8),
                      stat('판', '${r.rounds}판'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Surface(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, b) in ruleBullets(r).indexed) ...[
                          if (i > 0) const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                    color: g.withOpacity(0.15),
                                    shape: BoxShape.circle),
                                alignment: Alignment.center,
                                child: Text('${i + 1}',
                                    style: T.m(13, color: g, height: 1)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(b, style: T.b(15, height: 1.45)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (flow.chips.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('AI가 바꾼 것', style: T.b(13, color: C.muted)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in flow.chips)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0x0DFFFFFF),
                              borderRadius: BorderRadius.circular(999),
                              border:
                                  Border.all(color: C.think.withOpacity(0.4)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CustomPaint(
                                    size: Size(10, 10),
                                    painter: _Sparkle(Color(0xFFD6C4FF))),
                                const SizedBox(width: 6),
                                Text(c,
                                    style: T.b(13,
                                        color: const Color(0xFFD6C4FF),
                                        weight: FontWeight.w500)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ] else if (flow.explain.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(flow.explain,
                        style: T.b(13, color: C.muted, height: 1.5)),
                  ],
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          if (flow.issue == FlowIssue.offline)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _CardNote(
                dot: C.speak,
                text: NetWatch.serverOnly.value
                    ? '게임 서버가 쉬고 있어서 못 고쳤어. 이 게임은 그대로 할 수 있어'
                    : '인터넷이 안 돼서 못 고쳤어. 이 게임은 그대로 할 수 있어',
                action: '다시 해 보기',
                onAction: flow.retry,
              ),
            )
          else if (flow.issue == FlowIssue.mic)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _CardNote(
                dot: C.listen,
                text: '마이크가 꺼져 있어. 설정에서 켜 줘',
                action: '설정 열기',
                onAction: () => openAppSettings(context),
              ),
            )
          else if (flow.notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(flow.notice!,
                  textAlign: TextAlign.center,
                  style: T.b(13, color: C.speak, height: 1.45)),
            ),
          BigButton(label: '시작!', color: C.speak, onTap: onStart),
          const SizedBox(height: 10),
          if (flow.quotaOut) ...[
            _CardNote(
              dot: C.think,
              text: '오늘 만들기는 다 썼어.\n내일 또 만들 수 있어',
              action: onGames == null ? null : '다른 게임',
              onAction: onGames,
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: GhostButton(
                    label: '말로 고치기',
                    icon: Ic.mic,
                    height: 50,
                    onTap: () => flow.startListening(edit: true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GhostButton(
                      label: '다시 만들기',
                      icon: Ic.redo,
                      height: 50,
                      onTap: flow.regenerate),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('“더 빨리”, “넷이서”처럼 말하면 바로 바뀌어요',
                textAlign: TextAlign.center, style: T.b(12.5, color: C.muted)),
            const QuotaNote(top: 4),
          ],
        ],
      ),
    );
  }
}

/// 카드 안 작은 안내 줄: 점 + 글 + 오른쪽 작은 버튼.
class _CardNote extends StatelessWidget {
  const _CardNote(
      {required this.dot, required this.text, this.action, this.onAction});
  final Color dot;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Surface(
        radius: 18,
        tint: dot,
        tintSize: 0.5,
        padding: const EdgeInsets.fromLTRB(14, 7, 7, 7),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              Led(dot),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text,
                    style: T.b(13.5, height: 1.35, weight: FontWeight.w500)),
              ),
              if (action != null) ...[
                const SizedBox(width: 8),
                Press(
                  onTap: onAction,
                  semantics: action,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: dot.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: dot.withOpacity(0.4)),
                    ),
                    child: Text(action!,
                        style: T.b(13, color: C.text, weight: FontWeight.w500)),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
}

/// ✦ 모양 (글꼴에 없어서 직접 그린다).
class _Sparkle extends CustomPainter {
  const _Sparkle(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cx = w / 2, cy = h / 2;
    final k = w * 0.12;
    final path = Path()
      ..moveTo(cx, 0)
      ..quadraticBezierTo(cx + k, cy - k, w, cy)
      ..quadraticBezierTo(cx + k, cy + k, cx, h)
      ..quadraticBezierTo(cx - k, cy + k, 0, cy)
      ..quadraticBezierTo(cx - k, cy - k, cx, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Sparkle o) => o.color != color;
}

/// 오늘 남은 AI 횟수 (작게). 모르면 안 보인다.
class QuotaNote extends StatelessWidget {
  const QuotaNote({super.key, this.top = 0});
  final double top;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
        valueListenable: app.quotaLeft,
        builder: (_, left, __) => left == null
            ? const SizedBox.shrink()
            : Padding(
                padding: EdgeInsets.only(top: top),
                child: Text(
                  left <= 0
                      ? '오늘 만들기는 다 썼어 · 내일 또 만들 수 있어'
                      : '오늘 AI $left번 남았어요',
                  textAlign: TextAlign.center,
                  style: T.b(11.5,
                      color: left <= 0 ? C.speak : const Color(0xFF6E7689)),
                ),
              ),
      );
}
