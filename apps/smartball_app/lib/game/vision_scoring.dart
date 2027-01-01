// 비전 게임 5종의 점수 계산 (명세 §3). 순수 Dart.
//
// 서버는 위치(mm)와 칸(zone)만 준다. 점수는 여기서 game_type별로 계산한다.
// 기록(ThrowRecord) 목록에서 언제든 다시 계산하므로 "다시 찍기"로 바꿔도 맞다.

import 'dart:math';

import 'rule.dart';

/// `POST /vision/judge` 응답 (§3-3).
class JudgeResult {
  const JudgeResult({
    required this.ok,
    this.mat,
    this.x,
    this.y,
    this.confidence,
    this.zone,
    this.markers = const [],
    this.retake,
    this.hint,
  });

  final bool ok;
  final String? mat;
  final double? x, y, confidence;
  final String? zone;
  final List<int> markers;
  final String? retake;
  final String? hint;

  factory JudgeResult.fromJson(Map<String, dynamic> j) {
    final ball = j['ball'];
    double? d(Object? v) => v is num ? v.toDouble() : null;
    return JudgeResult(
      ok: j['ok'] == true,
      mat: j['mat'] as String?,
      x: ball is Map ? d(ball['x_mm']) : null,
      y: ball is Map ? d(ball['y_mm']) : null,
      confidence: ball is Map ? d(ball['confidence']) : null,
      zone: j['zone'] as String?,
      markers: [
        for (final m in (j['markers_found'] as List? ?? const []))
          if (m is int) m,
      ],
      retake: j['retake'] as String?,
      hint: j['hint'] as String?,
    );
  }

  /// 서버에 못 닿았을 때.
  factory JudgeResult.networkError(String hint) =>
      JudgeResult(ok: false, retake: 'NETWORK', hint: hint);

  /// 서버가 hint를 안 주면 쓸 말.
  String get hintText =>
      hint ??
      switch (retake) {
        'MARKERS_MISSING' => '매트 네 모서리가 다 보이게 위에서 찍어 줘',
        'BALL_NOT_FOUND' => '공이 안 보여. 공이 매트 위에 있니?',
        'BLURRY' => '사진이 흔들렸어. 다시 찍어 줘',
        'TWO_BALLS' => '공이 두 개 보여. 하나만 두고 찍어 줘',
        _ => '판정을 못 했어. 다시 찍어 줘',
      };
}

/// 공이 멈춘 곳.
class Landing {
  const Landing({this.zone, this.x, this.y, this.thrown = false});
  final String? zone;
  final double? x, y;

  /// 이번 투구에 THR(던짐)이 있었는지.
  final bool thrown;
}

/// 던질 차례 하나. [call]은 색 칸 맞히기에서 부른 색.
class ThrowPlan {
  const ThrowPlan(this.index, this.round, this.player, {this.call});
  final int index;
  final int round;
  final int player;
  final String? call;
}

class ThrowOutcome {
  const ThrowOutcome(this.success, this.text, {this.ring, this.cell, this.distance});
  final bool success;
  final String text;
  final int? ring;
  final int? cell;
  final double? distance;
}

class ThrowRecord {
  ThrowRecord(this.plan, this.landing, this.outcome, {this.manual = false});
  final ThrowPlan plan;
  final Landing landing;
  final ThrowOutcome outcome;
  final bool manual;
}

// ---- 칸 이름 읽기 ----
// 명세 예시는 "ring_1"뿐이라 칸 이름은 너그럽게 읽는다 (README의 열린 질문 참고).

const matCenterX = 400.0, matCenterY = 300.0;
const ringRadii = [60.0, 140.0, 240.0];
const colors = ['red', 'yellow', 'green', 'blue'];
const colorNames = {'red': '빨강', 'yellow': '노랑', 'green': '초록', 'blue': '파랑'};

/// 과녁 고리: 1(가운데)~3, 밖이면 0. 칸 이름을 못 읽으면 좌표로 계산.
int ringOf(Landing l) {
  final z = l.zone?.toLowerCase();
  if (z != null) {
    final m = RegExp(r'ring[_-]?([1-3])').firstMatch(z);
    if (m != null) return int.parse(m.group(1)!);
  }
  final d = distanceOf(l);
  if (d != null) {
    for (var i = 0; i < ringRadii.length; i++) {
      if (d <= ringRadii[i]) return i + 1;
    }
  }
  return 0;
}

/// 매트 가운데에서 거리(mm). 좌표가 없으면(손으로 고름) 고리 가운데쯤으로 어림.
double? distanceOf(Landing l) {
  if (l.x != null && l.y != null) {
    return sqrt(pow(l.x! - matCenterX, 2) + pow(l.y! - matCenterY, 2));
  }
  final z = l.zone?.toLowerCase();
  if (z == null) return null;
  final m = RegExp(r'ring[_-]?([1-3])').firstMatch(z);
  if (m == null) return null;
  return const [30.0, 100.0, 190.0][int.parse(m.group(1)!) - 1];
}

String? colorOf(String? zone) {
  final z = zone?.toLowerCase();
  if (z == null) return null;
  for (final c in colors) {
    if (z.contains(c) || z.contains(colorNames[c]!)) return c;
  }
  return null;
}

/// 3×3 칸 번호 1~9.
int? cellOf(String? zone) {
  final m = RegExp(r'[1-9]').firstMatch(zone ?? '');
  return m == null ? null : int.parse(m.group(0)!);
}

bool inGoal(String? zone) {
  final z = zone?.toLowerCase();
  return z == 'goal' || z == 'in' || z == 'goal_in' || z == 'inside';
}

// ---- game_type별 규칙 ----

abstract class VisionRules {
  VisionRules(this.rule, this.players, Random random) {
    plans = buildPlans(random);
  }

  final Rule rule;
  final int players;
  late final List<ThrowPlan> plans;

  String get mat => rule.strParam('mat');

  /// 미리 정해진 순서. 동적으로 정하는 게임(빙고)은 [next]를 바꾼다.
  List<ThrowPlan> buildPlans(Random random);

  ThrowPlan? next(List<ThrowRecord> done) =>
      done.length < plans.length ? plans[done.length] : null;

  /// 이번 투구 결과. [before]는 이 투구 전 기록(다시 찍으면 이전 결과는 빠짐).
  ThrowOutcome evaluate(ThrowPlan plan, Landing l, List<ThrowRecord> before);

  /// 사람별 점수.
  List<num> totals(List<ThrowRecord> records);

  /// 혼자 할 때 이기려면 필요한 점수.
  num get singleWinTarget;

  /// 던지기 전에 읽어 줄 말.
  String prompt(ThrowPlan plan) => '';

  /// 판정이 안 될 때 손으로 고를 칸 (id, 이름).
  List<(String, String)> get manualZones;

  /// 라운드 × 사람 × 횟수 순서.
  List<ThrowPlan> perPlayer(int perRound, {String? Function(int)? call}) {
    final out = <ThrowPlan>[];
    for (var r = 0; r < rule.rounds; r++) {
      for (var k = 0; k < perRound; k++) {
        for (var p = 0; p < players; p++) {
          out.add(ThrowPlan(out.length, r, p, call: call?.call(out.length)));
        }
      }
    }
    return out;
  }

  List<num> sumBy(List<ThrowRecord> records, num Function(ThrowRecord) f) {
    final s = List<num>.filled(players, 0);
    for (final r in records) {
      s[r.plan.player] += f(r);
    }
    return s;
  }
}

const _ringZones = [
  ('ring_1', '가운데 원'),
  ('ring_2', '가운데 둘레'),
  ('ring_3', '바깥 원'),
  ('out', '원 밖'),
];

/// 타깃 굴리기: 고리별 points[안→밖].
class TargetRollRules extends VisionRules {
  TargetRollRules(super.rule, super.players, super.random);

  late final List<int> points = (rule.params['points'] as List).cast<int>();

  @override
  List<ThrowPlan> buildPlans(Random random) => perPlayer(1);

  int pointsOf(int ring) => ring == 0 ? 0 : points[ring - 1];

  @override
  ThrowOutcome evaluate(ThrowPlan plan, Landing l, List<ThrowRecord> before) {
    final ring = ringOf(l);
    final pts = pointsOf(ring);
    final text = switch (ring) {
      1 => '가운데 명중! $pts점',
      2 || 3 => '$pts점!',
      _ => '원 밖이야, 0점',
    };
    return ThrowOutcome(pts > 0, text, ring: ring);
  }

  @override
  List<num> totals(List<ThrowRecord> records) =>
      sumBy(records, (r) => pointsOf(r.outcome.ring ?? 0));

  /// 혼자면 총점이 가운데 한 번 점수 이상이면 성공.
  @override
  num get singleWinTarget => max(1, points[0]);

  @override
  List<(String, String)> get manualZones => _ringZones;
}

/// 컬링: 라운드(엔드)마다 가장 가까운 돌의 주인이, 상대의 가장 가까운 돌보다
/// 가까운 자기 돌 수만큼 점수. 혼자면 하우스(바깥 원) 안에 멈춘 돌 수.
class CurlingRules extends VisionRules {
  CurlingRules(super.rule, super.players, super.random);

  late final int stones = rule.intParam('stones_per_player');
  static final double house = ringRadii.last;

  @override
  List<ThrowPlan> buildPlans(Random random) => perPlayer(stones);

  @override
  ThrowOutcome evaluate(ThrowPlan plan, Landing l, List<ThrowRecord> before) {
    final d = distanceOf(l);
    final inHouse = d != null && d <= house;
    return ThrowOutcome(
        inHouse, inHouse ? '가운데에서 ${(d / 10).round()}cm!' : '원 밖이야',
        ring: ringOf(l), distance: d);
  }

  @override
  List<num> totals(List<ThrowRecord> records) {
    final s = List<num>.filled(players, 0);
    for (var r = 0; r < rule.rounds; r++) {
      final inHouse = [
        for (final t in records)
          if (t.plan.round == r &&
              t.outcome.distance != null &&
              t.outcome.distance! <= house)
            t,
      ]..sort((a, b) => a.outcome.distance!.compareTo(b.outcome.distance!));
      if (inHouse.isEmpty) continue;
      if (players == 1) {
        s[0] += inHouse.length;
        continue;
      }
      final owner = inHouse.first.plan.player;
      final rival = inHouse
          .where((t) => t.plan.player != owner)
          .map((t) => t.outcome.distance!)
          .fold<double>(double.infinity, min);
      s[owner] += inHouse
          .where((t) => t.plan.player == owner && t.outcome.distance! < rival)
          .length;
    }
    return s;
  }

  @override
  num get singleWinTarget => (stones * rule.rounds / 2).ceil();

  @override
  List<(String, String)> get manualZones => _ringZones;
}

/// 색 칸 맞히기: 부른 색 칸에 멈추면 1점.
class ColorCallRules extends VisionRules {
  ColorCallRules(super.rule, super.players, super.random);

  @override
  List<ThrowPlan> buildPlans(Random random) {
    String? last;
    return perPlayer(rule.intParam('calls'), call: (_) {
      // 같은 색이 연달아 나오지 않게
      String c;
      do {
        c = colors[random.nextInt(colors.length)];
      } while (c == last);
      return last = c;
    });
  }

  @override
  String prompt(ThrowPlan plan) => '${colorNames[plan.call]} 칸에 굴려!';

  @override
  ThrowOutcome evaluate(ThrowPlan plan, Landing l, List<ThrowRecord> before) {
    final c = colorOf(l.zone);
    if (c == plan.call) return const ThrowOutcome(true, '딩동댕! 맞았어!');
    return ThrowOutcome(
        false, c == null ? '칸 밖이야!' : '${colorNames[c]} 칸이야, 아깝다!');
  }

  @override
  List<num> totals(List<ThrowRecord> records) =>
      sumBy(records, (r) => r.outcome.success ? 1 : 0);

  @override
  num get singleWinTarget => (plans.length / 2).ceil();

  @override
  List<(String, String)> get manualZones => [
        for (final c in colors) (c, colorNames[c]!),
        ('none', '칸 밖'),
      ];
}

/// 빙고: 멈춘 빈 칸을 차지. lines_to_win 줄을 먼저 만든 사람이 그 판을 이김.
/// rounds = 판 수. 점수 = 이긴 판 수.
class BingoRules extends VisionRules {
  BingoRules(super.rule, super.players, super.random);

  late final int linesToWin = rule.intParam('lines_to_win');

  /// 한 판에 던질 수 있는 최대 횟수 (칸이 다 안 차도 끝).
  int get maxThrowsPerBoard => players == 1 ? 12 : 18;

  static const lines = [
    [1, 2, 3], [4, 5, 6], [7, 8, 9], // 가로
    [1, 4, 7], [2, 5, 8], [3, 6, 9], // 세로
    [1, 5, 9], [3, 5, 7], // 대각선
  ];

  @override
  List<ThrowPlan> buildPlans(Random random) => const [];

  /// 판 [board]의 칸 주인 (칸 번호 → 사람).
  Map<int, int> boardOf(List<ThrowRecord> records, int board) => {
        for (final r in records)
          if (r.plan.round == board && r.outcome.success && r.outcome.cell != null)
            r.outcome.cell!: r.plan.player,
      };

  int linesOf(Map<int, int> owners, int player) => lines
      .where((line) => line.every((c) => owners[c] == player))
      .length;

  /// 판이 끝났으면 이긴 사람(없으면 -1), 안 끝났으면 null.
  int? boardWinner(List<ThrowRecord> records, int board) {
    final owners = boardOf(records, board);
    for (var p = 0; p < players; p++) {
      if (linesOf(owners, p) >= linesToWin) return p;
    }
    final thrown = records.where((r) => r.plan.round == board).length;
    if (owners.length == 9 || thrown >= maxThrowsPerBoard) return -1;
    return null;
  }

  @override
  ThrowPlan? next(List<ThrowRecord> done) {
    var board = 0;
    while (board < rule.rounds && boardWinner(done, board) != null) {
      board++;
    }
    if (board >= rule.rounds) return null;
    final inBoard = done.where((r) => r.plan.round == board).length;
    return ThrowPlan(done.length, board, (board + inBoard) % players);
  }

  @override
  ThrowOutcome evaluate(ThrowPlan plan, Landing l, List<ThrowRecord> before) {
    final cell = cellOf(l.zone);
    if (cell == null) return const ThrowOutcome(false, '칸 밖이야!');
    final owners = boardOf(before, plan.round);
    if (owners.containsKey(cell)) {
      return ThrowOutcome(false, '$cell번은 이미 찬 칸이야!', cell: cell);
    }
    owners[cell] = plan.player;
    final n = linesOf(owners, plan.player);
    return ThrowOutcome(
        true, n >= linesToWin ? '$cell번 칸! 빙고!' : '$cell번 칸 차지!',
        cell: cell);
  }

  @override
  List<num> totals(List<ThrowRecord> records) {
    final s = List<num>.filled(players, 0);
    for (var b = 0; b < rule.rounds; b++) {
      final w = boardWinner(records, b);
      if (w != null && w >= 0) s[w] += 1;
    }
    return s;
  }

  @override
  num get singleWinTarget => (rule.rounds / 2).ceil();

  @override
  List<(String, String)> get manualZones => [
        for (var c = 1; c <= 9; c++) ('cell_$c', '$c번'),
        ('none', '칸 밖'),
      ];
}

/// 골대 넣기: 골 구역에 멈추면 1골. allow_throw가 false면 던진(THR) 공은 무효.
class GoalRules extends VisionRules {
  GoalRules(super.rule, super.players, super.random);

  late final bool allowThrow = rule.boolParam('allow_throw');

  @override
  List<ThrowPlan> buildPlans(Random random) => perPlayer(rule.intParam('shots'));

  @override
  String prompt(ThrowPlan plan) =>
      allowThrow ? '골대에 넣어 봐!' : '출발선에서 굴려서 넣어!';

  @override
  ThrowOutcome evaluate(ThrowPlan plan, Landing l, List<ThrowRecord> before) {
    final goal = inGoal(l.zone);
    if (goal && l.thrown && !allowThrow) {
      return const ThrowOutcome(false, '던지면 안 돼, 굴려야 해!');
    }
    return goal
        ? const ThrowOutcome(true, '골인!')
        : const ThrowOutcome(false, '골대 밖이야!');
  }

  @override
  List<num> totals(List<ThrowRecord> records) =>
      sumBy(records, (r) => r.outcome.success ? 1 : 0);

  @override
  num get singleWinTarget => (plans.length / 2).ceil();

  @override
  List<(String, String)> get manualZones =>
      const [('goal', '골인'), ('out', '골대 밖')];
}

VisionRules visionRulesFor(Rule rule, int players, Random random) =>
    switch (rule.type) {
      GameType.targetRoll => TargetRollRules(rule, players, random),
      GameType.curling => CurlingRules(rule, players, random),
      GameType.colorCall => ColorCallRules(rule, players, random),
      GameType.bingo => BingoRules(rule, players, random),
      GameType.goal => GoalRules(rule, players, random),
      _ => throw ArgumentError('${rule.type.code}는 비전 게임이 아님'),
    };
