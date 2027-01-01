import 'dart:async';

import 'package:flutter/material.dart';

import '../../ball/ball_link.dart';
import '../../ball/virtual_ball.dart';
import '../../game/engine.dart';
import '../../game/rule.dart';
import '../../game/sensor_games.dart';
import '../../game/session_report.dart';
import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../ar/ar_screen.dart';
import '../home/voice_flow.dart';
import '../launch.dart' show goTabHook;
import '../system_states.dart';
import '../theme.dart';
import '../virtual_ball_panel.dart';
import '../welcome_screen.dart';
import '../widgets.dart';
import 'game_runner.dart';
import 'play_views.dart';
import 'result_view.dart';

/// 05·06 센서 게임 (플레이 → 펑! 고르기) → 07 결과.
class PlayScreen extends StatefulWidget {
  const PlayScreen(
      {super.key, required this.rule, this.players = const [], this.savedId});
  final Rule rule;
  final List<Profile> players;
  final String? savedId;

  @override
  State<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends State<PlayScreen> {
  late final GameRunner runner;
  bool _showPad = true;
  bool _leaving = false;

  /// 끊긴 공: 엔진 자리 → (공 자리 A/B, 이름, 실제 공 ID). 비어 있으면 정상.
  final _lost = <String, (String, String, String?)>{};
  bool _back = false; // "다시 이어졌어!" 보이는 중
  bool _searching = false;
  Timer? _backTimer;

  @override
  void initState() {
    super.initState();
    runner = GameRunner(widget.rule);
    runner.engine.playerNames = [for (final p in widget.players) p.nickname];
    runner.addListener(_onChange);
    runner.start();
    debugLastRunner = runner;
    app.balls.addListener(_onBalls);
  }

  // ---------------- 공 끊김 ----------------

  bool get _isCurrent => ModalRoute.of(context)?.isCurrent ?? true;

  void _onBalls() {
    if (!mounted || _leaving || runner.engine.finished) return;
    final conn = app.balls.connected;
    // 새로 끊긴 공
    for (final e in runner.links.entries) {
      if (!conn.contains(e.value) && !_lost.containsKey(e.key)) {
        final l = e.value;
        _lost[e.key] =
            (l.slot, app.ballLabel(l), l.isVirtual ? null : l.chipId);
      }
    }
    if (_lost.isEmpty) return;
    if (!runner.paused) {
      runner.pause();
      app.speech.stop();
      _backTimer?.cancel();
      _back = false;
      unawaited(_search());
    }
    // 같은 자리에 다시 이어진 공이 있으면 끼운다
    final used = {
      for (final e in runner.links.entries)
        if (!_lost.containsKey(e.key)) e.value
    };
    for (final key in [..._lost.keys]) {
      final slot = _lost[key]!.$1;
      var l = app.balls.link(slot);
      if (l == null || !conn.contains(l) || used.contains(l)) {
        // 공 하나 게임이면 아무 공이나
        l = runner.links.length == 1
            ? conn.where((c) => !used.contains(c)).firstOrNull
            : null;
      }
      if (l == null) continue;
      runner.rebind(key, l);
      used.add(l);
      _lost.remove(key);
    }
    setState(() {});
    if (_lost.isEmpty) _comeBack();
  }

  /// 다 돌아왔으면 "다시 이어졌어!" 잠깐 → 이어서.
  void _comeBack() {
    if (!_isCurrent) return; // 연결 화면에서 돌아오면 다시 부른다
    setState(() => _back = true);
    _backTimer?.cancel();
    _backTimer = Timer(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      setState(() => _back = false);
      runner.resume();
    });
  }

  /// 실제 공이면 끊긴 동안 계속 찾아서 다시 잇는다.
  Future<void> _search() async {
    if (_searching) return;
    _searching = true;
    try {
      while (mounted && _lost.isNotEmpty) {
        final ids = {
          for (final v in _lost.values)
            if (v.$3 != null) v.$3!
        };
        if (ids.isEmpty || app.demo) break;
        if (mounted) setState(() {});
        // 연결 화면이 열려 있으면 그쪽이 찾는다
        if (_isCurrent && !app.balls.scanning) {
          await app.balls.scan();
          final found = app.balls.scanResults
              .where((r) => ids.contains(r.device.remoteId.str))
              .firstOrNull;
          if (found != null && mounted && _lost.isNotEmpty) {
            await app.balls.connect(found);
          }
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    } finally {
      _searching = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _reconnect() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const WelcomeScreen(addBall: true)));
    if (!mounted) return;
    _onBalls();
    if (_lost.isEmpty && runner.paused && !_back) _comeBack();
  }

  Future<void> _useVirtual() async {
    for (final v in [..._lost.values]) {
      if (app.balls.link(v.$1)?.state != LinkState.connected) {
        await app.balls.addVirtual(v.$1);
      }
    }
    if (mounted) setState(() => _showPad = true);
  }

  void _quit() {
    app.ballAll(BallLight.off);
    _leaving = true;
    Navigator.pop(context);
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    if (runner.engine.finished && !_leaving) {
      _leaving = true;
      Future<void>.delayed(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          PageRouteBuilder<void>(
            transitionDuration: const Duration(milliseconds: 350),
            pageBuilder: (_, __, ___) => ResultScreen(
              engine: runner.engine,
              players: widget.players,
              savedId: widget.savedId,
              startedAt: runner.startedAt,
            ),
            transitionsBuilder: (_, a, __, child) =>
                FadeTransition(opacity: a, child: child),
          ),
        );
      });
    }
  }

  Future<void> _pause() async {
    final quit = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0xB3000000),
      builder: (ctx) => Dialog(
        backgroundColor: C.panel,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: const BorderSide(color: C.line)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('그만할까?', style: T.d(26), textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text('이번 판은 기록되지 않아요',
                  style: T.b(14, color: C.muted), textAlign: TextAlign.center),
              const SizedBox(height: 18),
              BigButton(
                  label: '계속하기',
                  color: C.text,
                  textColor: C.bg,
                  height: 54,
                  fontSize: 20,
                  onTap: () => Navigator.pop(ctx, false)),
              const SizedBox(height: 10),
              GhostButton(label: '그만하기', onTap: () => Navigator.pop(ctx, true)),
            ],
          ),
        ),
      ),
    );
    if (quit == true && mounted) {
      app.ballAll(BallLight.off);
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    app.balls.removeListener(_onBalls);
    _backTimer?.cancel();
    if (debugLastRunner == runner) debugLastRunner = null;
    runner.removeListener(_onChange);
    runner.dispose();
    app.speech.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = runner.engine;
    final virtual = runner.links.values.whereType<VirtualBall>().toList();
    final lostOverlay = _lost.isEmpty && !_back
        ? null
        : Positioned.fill(
            child: BallLostOverlay(
              names: _lost.isEmpty
                  ? [for (final l in runner.links.values) app.ballLabel(l)]
                  : [for (final v in _lost.values) v.$2],
              back: _back,
              searching: _searching,
              onReconnect: _reconnect,
              onVirtual: _useVirtual,
              onQuit: _quit,
            ),
          );
    if (e is BombPassEngine && e.phase == 'pick') {
      return Scaffold(
        body: Stack(
          children: [
            PickView(
                engine: e,
                players: widget.players,
                onPick: (p) => runner.act('pick:$p')),
            if (lostOverlay != null) lostOverlay,
          ],
        ),
      );
    }
    return Scaffold(
      body: Stack(
        children: [
          PlayView(
            engine: e,
            ring: ringValue(e, runner.deadlineTotal),
            moving: runner.moving,
            players: widget.players,
            onPause: _pause,
            onAction: runner.act,
            bottomExtra: virtual.isEmpty
                ? null
                : TextLink(_showPad ? '가상 공 숨기기' : '가상 공',
                    onTap: () => setState(() => _showPad = !_showPad)),
          ),
          if (virtual.isNotEmpty && _showPad)
            Positioned(
              left: 12,
              right: 12,
              top: context.topPad(112),
              child: VirtualBallPanel(balls: virtual),
            ),
          if (lostOverlay != null) lostOverlay,
        ],
      ),
    );
  }
}

/// 테스트에서 지금 게임을 들여다보려고.
@visibleForTesting
GameRunner? debugLastRunner;

/// 07 결과: 기록 저장 + "새 기록!".
class ResultScreen extends StatefulWidget {
  const ResultScreen({
    super.key,
    required this.engine,
    this.players = const [],
    this.savedId,
    required this.startedAt,
    this.demoNewBest,
  });
  final GameEngine engine;
  final List<Profile> players;
  final String? savedId;
  final DateTime startedAt;
  final bool? demoNewBest;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  bool _newBest = false;
  late final SessionReport report = buildReport(
    widget.engine,
    startedAt: widget.startedAt,
    endedAt: DateTime.now(),
    myGameId: widget.savedId,
    profileIds: [for (final p in widget.players) p.id],
  );

  @override
  void initState() {
    super.initState();
    _newBest = widget.demoNewBest ?? false;
    if (widget.demoNewBest == null) unawaited(_save());
  }

  Future<void> _save() async {
    try {
      final saved = await app.records.add(report, rule: widget.engine.rule);
      if (widget.savedId != null) await app.games.markPlayed(widget.savedId!);
      if (mounted && saved.anyNewBest) setState(() => _newBest = true);
    } catch (_) {}
  }

  void _again() {
    final rule = widget.engine.rule;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => rule.isVision
            ? ArScreen(
                rule: rule, players: widget.players, savedId: widget.savedId)
            : PlayScreen(
                rule: rule, players: widget.players, savedId: widget.savedId),
      ),
    );
  }

  void _home({bool edit = false}) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    goTabHook?.call(0);
    if (edit) {
      voiceFlow.showRule(widget.engine.rule);
      voiceFlow.startListening(edit: true);
    } else {
      voiceFlow.backHome();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ResultView(
          engine: widget.engine,
          players: widget.players,
          newBest: _newBest,
          metric: report.bestMetric,
          onAgain: _again,
          onEdit: () => _home(edit: true),
          onHome: _home,
        ),
      );
}
