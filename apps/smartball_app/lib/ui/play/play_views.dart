import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../game/engine.dart';
import '../../game/rule.dart';
import '../../game/sensor_games.dart';
import '../../services/repos.dart';
import '../ball_stage.dart';
import '../home/home_tab.dart' show cssAt;
import '../icons.dart';
import '../look.dart';
import '../theme.dart';
import '../widgets.dart';

Color gameBg(GameType t) => switch (t) {
      GameType.bombPass => const Color(0xFF2B160C),
      GameType.shakeCount => const Color(0xFF0F2A48),
      GameType.freeze => const Color(0xFF12293A),
      GameType.spinTop => const Color(0xFF2A1A4A),
      GameType.eggDelivery => const Color(0xFF33290B),
      _ => const Color(0xFF0F3A2A),
    };

/// 받침 글자 있으면 을, 없으면 를.
String objectParticle(String word) {
  if (word.isEmpty) return word;
  final c = word.codeUnitAt(word.length - 1);
  if (c < 0xAC00 || c > 0xD7A3) return '$word을';
  return (c - 0xAC00) % 28 == 0 ? '$word를' : '$word을';
}

/// "공룡 알 폭탄" → "공룡 알", "폭탄 돌리기" → "폭탄".
String bombNoun(String title) {
  var t = title.trim();
  for (final suffix in [' 폭탄', ' 돌리기']) {
    if (t.endsWith(suffix) && t.length > suffix.length) {
      t = t.substring(0, t.length - suffix.length);
    }
  }
  return t.isEmpty ? '폭탄' : t;
}

/// 사람 카드 아래 작은 글.
String playerStat(GameEngine e, int i) => switch (e) {
      BombPassEngine() => '진 횟수 ${e.booms[i]}',
      ShakeCountEngine() when e.phase == 'play' && e.counts.containsKey(i) =>
        '${e.counts[i]}번',
      ShakeCountEngine() =>
        e.names.length == 1 ? '성공 ${_n(e.scores[i])}' : '${_n(e.scores[i])}번',
      FreezeEngine() when e.phase == 'hold' && e.outPlayers.contains(i) => '탈락',
      FreezeEngine() => '버팀 ${_n(e.scores[i])}',
      SpinTopEngine() => '최고 ${_n(e.scores[i])}${e.unit}',
      EggDeliveryEngine() when e.legsDone.containsKey(i) =>
        '배달 ${e.legsDone[i]}/${e.legs}',
      EggDeliveryEngine() => '성공 ${_n(e.scores[i])}',
      _ => '${_n(e.scores[i])}점',
    };

String _n(num v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

/// 고리에 보일 값 0~1.
double ringValue(GameEngine e, Duration? total) {
  if (e is BombPassEngine) {
    if (e.phase != 'play') return 0;
    final ms = e.tickIntervalMs();
    return (1 - (ms - 300) / 1200).clamp(0.04, 1.0);
  }
  final r = e.remaining;
  if (r == null || total == null || total.inMilliseconds == 0) return 0;
  return (r.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

/// 사람 색: 고른 프로필 색, 없으면 자리 순서대로.
Color playerColor(List<Profile> players, int i) =>
    C.profileColor(i < players.length ? players[i].color : i);

/// 05 센서 게임 플레이.
class PlayView extends StatelessWidget {
  const PlayView({
    super.key,
    required this.engine,
    required this.ring,
    required this.moving,
    required this.onPause,
    required this.onAction,
    this.players = const [],
    this.bottomExtra,
  });

  final GameEngine engine;
  final double ring;
  final bool moving;
  final VoidCallback onPause;
  final ValueChanged<String> onAction;
  final List<Profile> players;
  final Widget? bottomExtra;

  @override
  Widget build(BuildContext context) {
    final e = engine;
    final rule = e.rule;
    final color = gameColor(rule.type);
    final isBomb = e is BombPassEngine;
    final playing = e.phase != 'ready' && e.phase != 'intro';
    final headline = isBomb && e.phase == 'play' ? '넘겨! 넘겨!' : e.headline;
    final detail = isBomb && e.phase == 'play'
        ? (e.speedup ? '째깍… 째깍… 점점 빨라져' : '째깍… 째깍…')
        : e.detail;
    final remaining = e.remaining;
    final roundNo =
        (e.turnIndex < e.turns.length ? e.turn.round : rule.rounds - 1) + 1;
    final light = Color.lerp(color, Colors.white, 0.45)!;
    final n = e.names.length;
    // 차례인 사람 (번갈아 게임). 폭탄은 누가 들었는지 공이 모른다.
    bool hot(int i) =>
        playing &&
        !isBomb &&
        n > 1 &&
        e.turn.players.length < n &&
        e.turn.players.contains(i);

    return StageBackground(
      // 고리 뒤 게임 색 번짐: 고리가 찰수록 진해진다
      color: playing
          ? Color.lerp(C.bg, color, 0.26 + 0.12 * ring)!
          : gameBg(rule.type),
      center: cssAt(50, 38),
      rx: 0.9,
      ry: 0.55,
      stop: 0.7,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, context.topPad(56), 20, 0),
            child: Row(
              children: [
                SizedBox(
                  width: 84,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: CircleButton(
                        icon: Ic.pause, onTap: onPause, semantics: '멈추기'),
                  ),
                ),
                Expanded(
                  child: Text(rule.title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.d(18)),
                ),
                SizedBox(
                  width: 84,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _RoundPill(roundNo, rule.rounds),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 300,
                  height: 300,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      if (playing)
                        OverflowBox(
                          maxWidth: 460,
                          maxHeight: 460,
                          child: Halo(color.withOpacity(0.16 + 0.12 * ring),
                              size: 460, stop: 0.7),
                        ),
                      Positioned.fill(
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: ring),
                          duration: const Duration(milliseconds: 300),
                          builder: (_, v, __) =>
                              CustomPaint(painter: RingPainter(v, color)),
                        ),
                      ),
                      BallStage(
                        mood: playing ? BallMood.bomb : BallMood.still,
                        glow: playing ? color : null,
                        size: 200,
                        tilt: -12,
                        decor: false,
                      ),
                      if (remaining != null && !isBomb)
                        Positioned(
                          bottom: 20,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 2),
                            decoration: BoxDecoration(
                                color: C.bg.withOpacity(0.85),
                                border:
                                    Border.all(color: color.withOpacity(0.35)),
                                borderRadius: BorderRadius.circular(999)),
                            child: Text(
                                '${(remaining.inMilliseconds / 1000).ceil()}',
                                style: T.m(18, color: light)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(headline,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: T.d(headline.length <= 9 ? 44 : 30, height: 1.15)),
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(detail,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.b(15, color: light, height: 1.4)),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, context.bottomPad(28)),
            child: Column(
              children: [
                if (e.actions.isNotEmpty) ...[
                  _Actions(
                      actions: e.actions, color: color, onAction: onAction),
                  const SizedBox(height: 14),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < n; i++) ...[
                      if (i > 0) SizedBox(width: n > 4 ? 6 : 8),
                      Expanded(
                        child: _PlayerCard(
                          name: e.names[i],
                          color: playerColor(players, i),
                          stat: playerStat(e, i),
                          hot: hot(i),
                          glow: color,
                          compact: n > 4,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _MovingPill(moving),
                    if (bottomExtra != null) ...[
                      const SizedBox(width: 12),
                      bottomExtra!,
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "2 / 3판" 알약 (숫자는 고정폭).
class _RoundPill extends StatelessWidget {
  const _RoundPill(this.round, this.rounds);
  final int round, rounds;

  @override
  Widget build(BuildContext context) => Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: C.glass,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: C.line),
        ),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: '$round', style: T.m(13)),
          TextSpan(text: ' / ', style: T.b(13, color: C.muted)),
          TextSpan(text: '$rounds', style: T.m(13, color: C.soft)),
          TextSpan(text: '판', style: T.b(13, color: C.soft)),
        ])),
      );
}

/// 공 상태 알약: 움직이면 초록 불이 빛난다.
class _MovingPill extends StatelessWidget {
  const _MovingPill(this.moving);
  final bool moving;

  @override
  Widget build(BuildContext context) => Container(
        height: 32,
        padding: const EdgeInsets.fromLTRB(11, 0, 14, 0),
        decoration: BoxDecoration(
          color: C.glass,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: C.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (moving) const Led(C.win) else const Dot(C.dim),
            const SizedBox(width: 8),
            Text(moving ? '공이 움직이는 중' : '공이 가만히 있어',
                style: T.b(12.5, color: C.soft, weight: FontWeight.w500)),
          ],
        ),
      );
}

/// 사람 카드: 아바타 + 닉네임 + 작은 글. 차례인 사람은 게임 색으로 빛나며 살짝 뜬다.
class _PlayerCard extends StatelessWidget {
  const _PlayerCard({
    required this.name,
    required this.color,
    required this.stat,
    required this.hot,
    required this.glow,
    this.compact = false,
  });
  final String name, stat;
  final Color color, glow;
  final bool hot, compact;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final light = Color.lerp(glow, Colors.white, 0.45)!;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: hot ? 1 : 0),
      duration: Duration(milliseconds: still ? 0 : 250),
      curve: Curves.easeOut,
      builder: (_, t, child) => Transform.translate(
        offset: Offset(0, -4 * t),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(color: glow.withOpacity(0.35 * t), blurRadius: 24),
            ],
          ),
          child: Surface(
            radius: 18,
            padding:
                EdgeInsets.symmetric(horizontal: compact ? 4 : 8, vertical: 12),
            border: Color.lerp(C.line, glow.withOpacity(0.7), t),
            child: Column(
              children: [
                Avatar(name, color, size: compact ? 26 : 30),
                const SizedBox(height: 8),
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.b(14, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(stat,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.b(11.5, color: Color.lerp(C.muted, light, t)!)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions(
      {required this.actions, required this.color, required this.onAction});
  final List<UiAction> actions;
  final Color color;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final first = actions.first;
    final primary = first.id == 'start' ||
        first.id.startsWith('leg:') && actions.length == 1;
    return Column(
      children: [
        if (primary)
          BigButton(
            label: first.label,
            color: color,
            textColor: const Color(0xFF14110A),
            height: 58,
            fontSize: 22,
            onTap: () => onAction(first.id),
          ),
        if (!primary || actions.length > 1)
          Padding(
            padding: EdgeInsets.only(top: primary ? 10 : 0),
            child: Row(
              children: [
                for (final (i, a) in actions.skip(primary ? 1 : 0).indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                      child: GhostButton(
                          label: a.label, onTap: () => onAction(a.id))),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// 원 둘레 진행 고리: 빛번짐 + 바깥 눈금 4개 (300 상자 기준 반지름 136).
class RingPainter extends CustomPainter {
  RingPainter(this.value, this.color, {this.width = 10});
  final double value;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 300;
    final c = size.center(Offset.zero);
    final r = 136 * s;
    final rect = Rect.fromCircle(center: c, radius: r);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * s;
    canvas.drawCircle(c, r, p..color = color.withOpacity(0.12));
    // 눈금: 12·3·6·9시
    final tick = Paint()
      ..color = Colors.white.withOpacity(0.18)
      ..strokeWidth = 2 * s;
    for (var k = 0; k < 4; k++) {
      final d = Offset(math.cos(k * math.pi / 2), math.sin(k * math.pi / 2));
      canvas.drawLine(c + d * (140 * s), c + d * (148 * s), tick);
    }
    if (value > 0) {
      final sweep = math.pi * 2 * value;
      p.strokeCap = StrokeCap.round;
      canvas.drawArc(
          rect,
          -math.pi / 2,
          sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width * s + 4
            ..strokeCap = StrokeCap.round
            ..color = color.withOpacity(0.8)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
      canvas.drawArc(rect, -math.pi / 2, sweep, false, p..color = color);
    }
  }

  @override
  bool shouldRepaint(RingPainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.color != color;
}

/// 06 펑! 누가 들고 있었어?
class PickView extends StatelessWidget {
  const PickView(
      {super.key,
      required this.engine,
      required this.onPick,
      this.players = const []});
  final BombPassEngine engine;
  final ValueChanged<int> onPick;
  final List<Profile> players;

  @override
  Widget build(BuildContext context) {
    final e = engine;
    final n = e.names.length;
    final rowH = n > 4 ? 60.0 : 72.0;
    return StageBackground(
      color: const Color(0xFF5A1414),
      center: cssAt(50, 22),
      rx: 1.1,
      ry: 0.55,
      stop: 0.72,
      edge: C.lose,
      edgeWidth: 4,
      edgeBlur: 90,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            22, context.topPad(70), 22, context.bottomPad(40)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(
                child: BallStage(mood: BallMood.boom, size: 150, decor: false)),
            const SizedBox(height: 6),
            Text('펑!',
                textAlign: TextAlign.center,
                style: T.d(64, color: C.lose, height: 1)),
            const SizedBox(height: 6),
            Text('공도 빨갛게 깜빡이고 길게 떨렸어',
                textAlign: TextAlign.center,
                style: T.b(15, color: const Color(0xFFFFB3B3))),
            const SizedBox(height: 28),
            Text('${objectParticle(bombNoun(e.rule.title))} 누가 들고 있었어?',
                textAlign: TextAlign.center, style: T.d(28, height: 1.25)),
            const SizedBox(height: 20),
            for (var i = 0; i < n; i++) ...[
              if (i > 0) SizedBox(height: n > 4 ? 8 : 10),
              Press(
                onTap: () => onPick(i),
                semantics: e.names[i],
                child: SizedBox(
                  height: rowH,
                  child: Surface(
                    radius: 22,
                    tint: C.lose,
                    tintAt: const Alignment(1.1, 0),
                    tintSize: 0.9,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        Avatar(e.names[i], playerColor(players, i),
                            size: n > 4 ? 32 : 36),
                        const SizedBox(width: 14),
                        Expanded(
                            child: Text(e.names[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.d(22))),
                        Text.rich(TextSpan(children: [
                          TextSpan(
                              text: '진 횟수 ', style: T.b(13, color: C.muted)),
                          TextSpan(
                              text: '${e.booms[i]}',
                              style: T.m(18, color: C.soft)),
                        ])),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const Spacer(),
            Text('공은 누가 들었는지까지는 몰라요.\n다 같이 보고 직접 골라 주세요.',
                textAlign: TextAlign.center,
                style: T.b(13, color: C.muted, height: 1.6)),
          ],
        ),
      ),
    );
  }
}
