import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../game/engine.dart';
import '../../game/sensor_games.dart';
import '../../game/session_report.dart';
import '../../services/repos.dart';
import '../ball_stage.dart';
import '../home/home_tab.dart' show cssAt;
import '../icons.dart';
import '../look.dart';
import '../theme.dart';
import '../widgets.dart';
import 'play_views.dart';

/// 순위 (같은 점수는 같은 등수: 1, 1, 3).
List<(int rank, int player)> rankPlayers(List<num> scores,
    {bool lowerIsBetter = false}) {
  final order = List.generate(scores.length, (i) => i)
    ..sort((a, b) => lowerIsBetter
        ? scores[a].compareTo(scores[b])
        : scores[b].compareTo(scores[a]));
  final out = <(int, int)>[];
  for (var k = 0; k < order.length; k++) {
    final rank = k > 0 && scores[order[k]] == scores[order[k - 1]]
        ? out[k - 1].$1
        : k + 1;
    out.add((rank, order[k]));
  }
  return out;
}

/// 받침 있으면 "이랑", 없으면 "랑" (한글 아닌 끝 글자는 "이랑").
String _rang(String w) {
  if (w.isEmpty) return w;
  final c = w.codeUnitAt(w.length - 1);
  if (c < 0xAC00 || c > 0xD7A3) return '$w이랑';
  return (c - 0xAC00) % 28 == 0 ? '$w랑' : '$w이랑';
}

/// "하늘", "하늘이랑 서아", "하늘, 도윤이랑 서아".
String joinNames(List<String> names) {
  if (names.length <= 1) return names.join();
  final head = names.sublist(0, names.length - 1);
  return '${[...head.take(head.length - 1), _rang(head.last)].join(', ')} '
      '${names.last}';
}

/// 순위 줄의 큰 숫자 + 작은 단위 ("0" "번 짐").
(String, String) _valueUnit(GameEngine e, int p) {
  if (e is BombPassEngine) return ('${e.booms[p]}', '번 짐');
  final s = playerStat(e, p);
  final m = RegExp(r'^(.*?)\s*([\d.]+(?:/\d+)?)(.*)$').firstMatch(s);
  if (m == null) return (s, '');
  final label = m.group(1)!.trim();
  var unit = m.group(3)!.trim();
  if (unit.isEmpty) {
    unit = switch (label) { '버팀' => '번 버팀', '성공' => '번 성공', _ => label };
  }
  return (m.group(2)!, unit);
}

/// 07 결과.
class ResultView extends StatelessWidget {
  const ResultView({
    super.key,
    required this.engine,
    required this.newBest,
    required this.metric,
    required this.onAgain,
    required this.onEdit,
    required this.onHome,
    this.players = const [],
  });

  final GameEngine engine;
  final bool newBest;
  final Metric? metric;
  final VoidCallback onAgain, onEdit, onHome;
  final List<Profile> players;

  @override
  Widget build(BuildContext context) {
    final e = engine;
    final r = e.result!;
    final rule = e.rule;
    final won = r.won;
    final accent = won ? C.win : C.lose;
    final title = e.names.length == 1 || e.isTeam
        ? (won ? rule.texts.win : rule.texts.lose)
        : r.winners.isEmpty
            ? rule.texts.lose
            : '${joinNames([for (final w in r.winners) e.names[w]])}\n'
                '${rule.texts.win}';
    final longest =
        title.split('\n').fold<int>(0, (m, l) => l.length > m ? l.length : m);
    final ranks = rankPlayers(e.scores);
    final still = MediaQuery.disableAnimationsOf(context);
    final ballY = context.topPad(70) + 85;

    return StageBackground(
      color: won ? const Color(0xFF0F3A2A) : const Color(0xFF3A1416),
      center: cssAt(50, 18),
      rx: 1.1,
      ry: 0.55,
      stop: 0.66,
      child: Stack(
        children: [
          if (won && !still)
            Positioned.fill(
              child: IgnorePointer(
                child: _Confetti(
                  origin: ballY,
                  colors: [
                    C.win,
                    C.speak,
                    gameColor(rule.type),
                    C.text,
                    C.listen
                  ],
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
                22, context.topPad(70), 22, context.bottomPad(28)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 170,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Halo(accent.withOpacity(0.28), size: 210, stop: 0.64),
                      BallStage(
                          mood: won ? BallMood.win : BallMood.lose,
                          size: 150,
                          decor: false),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(title,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    style: T.d(longest > 10 ? 30 : 36, height: 1.15)),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        '${rule.title} · ${rule.rounds}판 끝',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.b(14,
                            color: won
                                ? const Color(0xFF9FE8C4)
                                : const Color(0xFFFFB3B3)),
                      ),
                    ),
                    if (newBest && metric != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: C.speak,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text('새 기록! ${metric!.label}',
                            style: T.b(12.5,
                                color: const Color(0xFF1B1606),
                                weight: FontWeight.w700)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 20),
                for (final (k, (rank, p)) in ranks.take(4).indexed) ...[
                  if (k > 0) const SizedBox(height: 8),
                  _Pop(
                    delay: Duration(milliseconds: 200 + 120 * k),
                    still: still,
                    child: _RankRow(
                      rank: rank,
                      name: e.names[p],
                      color: playerColor(players, p),
                      value: _valueUnit(e, p),
                      faded: e.names.length > 1 &&
                          !r.winners.contains(p) &&
                          !e.isTeam,
                    ),
                  ),
                ],
                const Spacer(),
                BigButton(
                  label: '한 번 더!',
                  color: C.win,
                  textColor: const Color(0xFF062014),
                  fontSize: 23,
                  onTap: onAgain,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                        child: GhostButton(
                            label: '말로 바꾸기', icon: Ic.mic, onTap: onEdit)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: GhostButton(
                            label: '홈으로', icon: Ic.home, onTap: onHome)),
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

/// 순위 한 줄: 메달 동그라미 + 아바타 + 이름 + 큰 숫자·작은 단위.
class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.name,
    required this.color,
    required this.value,
    required this.faded,
  });
  final int rank;
  final String name;
  final Color color;
  final (String, String) value;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final first = rank == 1;
    return Opacity(
      opacity: faded ? 0.78 : 1,
      child: Surface(
        radius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: first ? C.speak.withOpacity(0.45) : null,
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: first ? C.speak : C.s2,
                border: first ? null : Border.all(color: C.line),
              ),
              child: Text('$rank',
                  style:
                      T.m(14, color: first ? const Color(0xFF2A1D00) : C.soft)),
            ),
            const SizedBox(width: 12),
            Avatar(name, color),
            const SizedBox(width: 12),
            Expanded(
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.b(16, weight: FontWeight.w600))),
            Text(value.$1, style: T.m(22, height: 1.1)),
            if (value.$2.isNotEmpty) ...[
              const SizedBox(width: 5),
              Text(value.$2, style: T.b(12.5, color: C.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

/// 살짝 커지며 나타나기 (순서대로).
class _Pop extends StatefulWidget {
  const _Pop({required this.delay, required this.child, this.still = false});
  final Duration delay;
  final Widget child;
  final bool still;

  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  static const _len = 380;
  late final total = widget.delay.inMilliseconds + _len;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: total));
  late final Animation<double> _a = CurvedAnimation(
      parent: _c,
      curve: Interval(widget.delay.inMilliseconds / total, 1,
          curve: Curves.easeOutBack));

  @override
  void initState() {
    super.initState();
    if (widget.still) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _a,
        builder: (_, child) => Opacity(
          opacity: _a.value.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.9 + 0.1 * _a.value, child: child),
        ),
        child: widget.child,
      );
}

/// 색종이: 공에서 위로 터져 떨어지고 3초쯤 뒤 사라진다.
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
    final rnd = math.Random(7);
    return [
      for (var i = 0; i < 90; i++)
        _Bit(
          dx: (rnd.nextDouble() - 0.5) * 60,
          vx: (rnd.nextDouble() - 0.5) * 9,
          vy: -rnd.nextDouble() * 9 - 3,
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
    // 60fps 한 칸씩 움직이던 식을 시간으로 푼 것 (중력 0.22, 공기 0.99)
    final f = age * 60;
    final drag = (1 - math.pow(0.99, f)) / 0.01;
    final fade = math.max(0.0, 1 - age / 3.2);
    final floor = origin + 330;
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
