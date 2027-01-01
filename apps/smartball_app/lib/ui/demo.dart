// 화면 확인용 (`--dart-define=SCREEN=<이름>`): 공·서버·마이크 없이 디자인 15개 + 새 화면 2개를
// 대표 상태로 연다. 이름 = docs/design/app_v2의 파일 이름 (Main, Listen, …) + Nickname, WhoPlays.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/engine.dart';
import '../game/rule.dart';
import '../game/sensor_games.dart';
import '../game/session_report.dart';
import '../game/vision_scoring.dart';
import '../protocol/messages.dart';
import '../services/api_client.dart' show TalkLine;
import '../services/app_state.dart';
import '../services/repos.dart';
import 'ar/ar_screen.dart';
import 'home/home_tab.dart' show cssAt;
import 'home/home_views.dart';
import 'home/voice_flow.dart';
import 'play/play_screen.dart';
import 'play/play_views.dart';
import 'profiles/nickname_screen.dart';
import 'profiles/who_plays.dart';
import 'shell.dart';
import 'talk/talk_flow.dart';
import 'talk/talk_screen.dart';
import 'theme.dart';
import 'welcome_screen.dart';
import 'widgets.dart';

const demoScreens = [
  'Main', 'Listen', 'Think', 'Card', 'Play', 'Pick', 'Result', 'ArSetup',
  'ArLive', //
  'ArResult', 'ArBingo', 'Games', 'Records', 'Ball', 'Welcome', 'Nickname',
  'WhoPlays', 'Talk', 'TalkListen',
];

Future<Rule> _asset(String id,
    [void Function(Map<String, dynamic> j)? edit]) async {
  final j = jsonDecode(await rootBundle.loadString('assets/games/$id.json'))
      as Map<String, dynamic>;
  edit?.call(j);
  return Rule.fromJson(j);
}

/// 디자인 04의 "공룡 알 폭탄".
Future<Rule> dinoBomb() => _asset('bomb-pass', (j) {
      j['id'] = 'dino-egg-bomb';
      j['title'] = '공룡 알 폭탄';
      (j['players'] as Map)['count'] = 3;
      (j['params'] as Map)
        ..['fuse_min_s'] = 15
        ..['fuse_max_s'] = 25;
      (j['texts'] as Map)
        ..['intro'] = '공룡 알이 깨지기 전에 친구에게 넘겨!'
        ..['lose'] = '펑! 공룡 알이 깨졌어!';
    });

/// 플레이·결과 화면의 세 사람.
final _trio = [demoProfiles[0], demoProfiles[3], demoProfiles[2]];

const demoProfiles = [
  Profile('p1', '하늘', 0),
  Profile('p2', '도윤', 1),
  Profile('p3', '서아', 2),
  Profile('p4', '민준', 3),
];

/// ar_setup.jpg (1170×2532)에서 매트 마커 네 개의 중심 픽셀.
final demoMatH = demoH(
    const [(192.5, 1057.3), (976.2, 1057.3), (1114.3, 1560.0), (57.0, 1560.0)]);

class DemoScreen extends StatefulWidget {
  const DemoScreen({super.key, required this.name});
  final String name;
  @override
  State<DemoScreen> createState() => _DemoScreenState();
}

class _DemoScreenState extends State<DemoScreen> {
  Widget? _child;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _build() async {
    final w = await _make(widget.name);
    if (mounted) setState(() => _child = w);
  }

  Future<Widget> _make(String name) async {
    final f = voiceFlow;
    switch (name) {
      case 'Main':
        return const AppShell();
      case 'Listen':
        f
          ..phase = VoicePhase.listening
          ..heard = '폭탄 돌리기 하자!\n우리 셋이야';
        var t = 0.0;
        _timer = Timer.periodic(const Duration(milliseconds: 80), (_) {
          t += 0.08;
          f.level.value = (0.45 + 0.4 * math.sin(t * 5) * math.sin(t * 1.7))
              .clamp(0.0, 1.0);
        });
        return const AppShell();
      case 'Think':
        f
          ..phase = VoicePhase.thinking
          ..heard = '폭탄 돌리기, 셋이서'
          ..thinkStep = 1;
        return const AppShell();
      case 'Card':
        app.quotaLeft.value = 42;
        f
          ..rule = await dinoBomb()
          ..chips = const ['시간 15~25초', '인원 3명', '공룡 이야기']
          ..phase = VoicePhase.card;
        return const AppShell();
      case 'Play':
        final rule = await dinoBomb();
        return PlayDemo(rule: rule, ring: 0.62);
      case 'Pick':
        final rule = await dinoBomb();
        final e = BombPassEngine(rule, _Quiet())
          ..playerNames = [for (final p in _trio) p.nickname];
        e.start(Duration.zero);
        e.act('start', Duration.zero);
        e.tick(const Duration(seconds: 61));
        return Scaffold(
            body: PickView(engine: e, players: _trio, onPick: (_) {}));
      case 'Result':
        final rule = await dinoBomb();
        final e = BombPassEngine(rule, _Quiet())
          ..playerNames = [for (final p in _trio) p.nickname];
        var now = Duration.zero;
        e.start(now);
        for (var r = 0; r < 3; r++) {
          e.act('start', now);
          now += const Duration(seconds: 61);
          e.tick(now);
          e.act('pick:1', now);
        }
        return ResultScreen(
            engine: e,
            players: _trio,
            startedAt: DateTime.now(),
            demoNewBest: false);
      case 'ArSetup':
        return ArScreen(
          rule: await _asset('target-roll'),
          demo: const ArDemo(
              backdrop: 'assets/demo/ar_setup.jpg', markers: 3, started: false),
        );
      case 'ArLive':
        return ArScreen(
          rule: await _asset('target-roll'),
          demo: ArDemo(
            backdrop: 'assets/demo/ar_setup.jpg',
            h: demoMatH,
            trail: const [
              (330, 560), (338, 520), (350, 478), (366, 432), (382, 388), //
              (398, 346), (412, 304), (424, 266), (432, 236),
            ],
            ball: (436, 222),
            setup: (e) {
              e.act('stopped', Duration.zero);
              e.applyJudge(
                  const JudgeResult(ok: true, zone: 'ring_1', x: 410, y: 296));
              e.act('next', Duration.zero);
              e.onEvent('A', const MoveEvent(1), Duration.zero);
            },
          ),
        );
      case 'ArResult':
        return ArScreen(
          rule: await _asset('target-roll'),
          demo: ArDemo(
            backdrop: 'assets/demo/ar_setup.jpg',
            h: demoMatH,
            ball: (461, 238),
            setup: (e) {
              e.act('stopped', Duration.zero);
              e.applyJudge(
                  const JudgeResult(ok: true, zone: 'ring_1', x: 410, y: 296));
              e.act('next', Duration.zero);
              e.onEvent('A', const MoveEvent(1), Duration.zero);
              e.onEvent('A', const StopEvent(2, 800), Duration.zero);
              e.applyJudge(const JudgeResult(
                  ok: true, zone: 'ring_2', x: 461, y: 238.5));
            },
          ),
        );
      case 'ArBingo':
        return ArScreen(
          rule: await _asset('bingo'),
          demo: ArDemo(
            backdrop: 'assets/demo/ar_bingo.jpg',
            drawOverlay: false,
            setup: (e) {
              for (final (i, c) in [1, 3, 5, 7, 9].indexed) {
                e.act('stopped', Duration.zero);
                e.applyJudge(JudgeResult(ok: true, zone: 'cell_$c'));
                if (i < 4) e.act('next', Duration.zero);
              }
            },
          ),
        );
      case 'Games':
        return const AppShell(initialTab: 1);
      case 'Records':
        return AppShell(
            initialTab: 2, demoRecords: _records(), demoProfiles: demoProfiles);
      case 'Ball':
        return const AppShell(initialTab: 3, demoProfiles: demoProfiles);
      case 'Welcome':
        return const WelcomeScreen();
      case 'Talk':
        return TalkScreen(
            flow: TalkFlow()
              ..phase = TalkPhase.speaking
              ..light = const Color(0xFF14DC50)
              ..lines.addAll(const [
                TalkLine(true, '공룡은 왜 없어졌어?'),
                TalkLine(false,
                    '아주 큰 돌덩이가 우주에서 떨어져서 날씨가 추워졌대. 그래도 새는 공룡의 먼 친척이야!'),
              ]));
      case 'TalkListen':
        return TalkScreen(
            flow: TalkFlow()
              ..phase = TalkPhase.listening
              ..light = const Color(0xFF005AFF)
              ..heard = '그럼 닭도 공룡이야?'
              ..level.value = 0.6);
      case 'Nickname':
        return const NicknameScreen(first: true);
      case 'WhoPlays':
        final rule = await dinoBomb();
        voiceFlow
          ..rule = rule
          ..phase = VoicePhase.card;
        return Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              StageBackground(
                color: const Color(0xFF3A2E0C),
                center: cssAt(50, 12),
                rx: 1.1,
                ry: 0.45,
                stop: 0.7,
                child: CardView(flow: voiceFlow, onStart: () {}),
              ),
              const ColoredBox(color: Color(0xB3000000)),
              Align(
                alignment: Alignment.bottomCenter,
                child: WhoPlaysView(
                  profiles: demoProfiles,
                  need: 3,
                  title: rule.title,
                  initial: const ['p1', 'p3'],
                  onDone: (_) {},
                ),
              ),
            ],
          ),
        );
    }
    return Scaffold(
      body: Center(
        child: Text('모르는 화면: $name\n${demoScreens.join(', ')}',
            textAlign: TextAlign.center, style: T.b(14, color: C.muted)),
      ),
    );
  }

  RecordsSummary _records() {
    final now = DateTime.now();
    return RecordsSummary(
      sessionsToday: 6,
      gameTypesToday: 3,
      newBestsToday: 2,
      bests: [
        BestRecord(GameType.shakeCount, '흔들기 챌린지',
            const Metric('shakes_in_10s', 7, '번', true), now, true, '하늘'),
        BestRecord(GameType.spinTop, '팽이 왕',
            const Metric('turns', 12, '바퀴', true), now, false, '하늘'),
        BestRecord(GameType.targetRoll, '타깃 굴리기',
            const Metric('score', 70, '점', true), now, true, '하늘'),
        BestRecord(GameType.freeze, '얼음 땡',
            const Metric('hold_s', 8, '초', true), now, false, '하늘'),
      ],
      recent: [
        RecentGame('mine:abc', '공룡 알 폭탄', GameType.bombPass, 3, now, null),
        RecentGame(
            'catalog:target-roll', '타깃 굴리기', GameType.targetRoll, 1, now, null),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      _child ?? const Scaffold(backgroundColor: C.bg, body: SizedBox.expand());
}

class _Quiet implements GameOutput {
  @override
  void send(String slot, BallCommand cmd) {}
  @override
  void say(String text) {}
}

/// 05 플레이 화면 (엔진은 진짜, 고리 값만 고정).
class PlayDemo extends StatefulWidget {
  const PlayDemo({super.key, required this.rule, required this.ring});
  final Rule rule;
  final double ring;
  @override
  State<PlayDemo> createState() => _PlayDemoState();
}

class _PlayDemoState extends State<PlayDemo> {
  late final GameEngine e = BombPassEngine(widget.rule, _Quiet())
    ..playerNames = [for (final p in _trio) p.nickname];

  @override
  void initState() {
    super.initState();
    e.start(Duration.zero);
    e.act('start', Duration.zero);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: PlayView(
          engine: e,
          players: _trio,
          ring: widget.ring,
          moving: true,
          onPause: () {},
          onAction: (_) {},
        ),
      );
}
