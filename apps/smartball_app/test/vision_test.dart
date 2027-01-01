import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartball_app/game/vision_game.dart';
import 'package:smartball_app/game/vision_scoring.dart';

import 'fakes.dart';

/// 정해 둔 응답을 차례로 돌려주는 가짜 판정 서버.
class FakeJudge implements VisionJudge {
  FakeJudge(this.responses);
  final List<Map<String, dynamic>> responses;
  final calls = <(String, String)>[];
  @override
  Future<JudgeResult> judge(List<int> jpeg,
      {required String mat, required String ball}) async {
    calls.add((mat, ball));
    return JudgeResult.fromJson(responses.removeAt(0));
  }
}

Map<String, dynamic> okZone(String mat, String? zone, {double x = 0, double y = 0}) => {
      'ok': true,
      'mat': mat,
      'ball': {'x_mm': x, 'y_mm': y, 'confidence': 0.9},
      'zone': zone,
      'markers_found': [0, 1, 2, 3],
      'retake': null,
    };

const vibrating = {'PAT,OK', 'PAT,FAIL', 'PAT,TICK', 'PAT,BOOM'};

void main() {
  late FakeOutput out;
  late Ev ev;
  setUp(() {
    out = FakeOutput();
    ev = Ev();
  });

  /// 공이 굴러서 멈추고 사진을 찍는 한 번.
  Future<void> roll(VisionGameEngine g, {bool thrown = false}) async {
    g.onEvent('A', ev.mov(), s(0));
    if (thrown) g.onEvent('A', ev.thr(), s(0.5));
    g.onEvent('A', ev.stp(), s(1));
    await g.submitPhoto([1, 2, 3]);
  }

  group('판정 응답 읽기', () {
    test('성공 응답', () {
      final r = JudgeResult.fromJson(okZone('target_rings', 'ring_1', x: 412.3, y: 288));
      expect((r.ok, r.zone, r.x, r.y), (true, 'ring_1', 412.3, 288.0));
      expect(r.markers, [0, 1, 2, 3]);
    });
    test('실패 응답과 기본 힌트', () {
      final r = JudgeResult.fromJson({'ok': false, 'retake': 'BLURRY', 'hint': null});
      expect(r.ok, isFalse);
      expect(r.hintText, contains('흔들렸어'));
      final h = JudgeResult.fromJson({'ok': false, 'retake': 'TWO_BALLS', 'hint': '하나만!'});
      expect(h.hintText, '하나만!');
    });
  });

  group('칸 이름 읽기', () {
    test('고리: 이름 우선, 없으면 좌표', () {
      expect(ringOf(const Landing(zone: 'ring_2')), 2);
      expect(ringOf(const Landing(zone: 'outside', x: 400, y: 300)), 1);
      expect(ringOf(const Landing(x: 400, y: 420)), 2); // 120mm
      expect(ringOf(const Landing(x: 400, y: 539)), 3); // 239mm
      expect(ringOf(const Landing(x: 700, y: 300)), 0);
      expect(ringOf(const Landing(zone: 'out')), 0);
    });
    test('색·칸 번호·골', () {
      expect(colorOf('red'), 'red');
      expect(colorOf('cell_blue'), 'blue');
      expect(colorOf('gap'), isNull);
      expect(cellOf('cell_7'), 7);
      expect(cellOf('none'), isNull);
      expect(inGoal('goal'), isTrue);
      expect(inGoal('out'), isFalse);
    });
  });

  group('TARGET_ROLL', () {
    test('3라운드 점수 합, 촬영 중 진동 없음, CAPTURE 전송', () async {
      final judge = FakeJudge([
        okZone('target_rings', 'ring_1'),
        okZone('target_rings', 'ring_3'),
        okZone('target_rings', null, x: 50, y: 50),
      ]);
      final g = VisionGameEngine(ruleFor('target-roll'), out, judge)..start(s(0));
      expect(g.phase, 'ready');
      expect(out.bodies(), ['MODE,GAME', 'PAT,TICK']);
      out.clear();
      g.onEvent('A', ev.mov(), s(0));
      expect(g.phase, 'moving');
      g.onEvent('A', ev.stp(), s(1));
      expect(g.phase, 'stopped');
      expect(out.bodies(), ['PAT,CAPTURE']);
      expect(out.said.last, '사진 찍어 줘!');
      await g.submitPhoto([1]);
      expect(g.phase, 'scored');
      expect(g.scores, [30]);
      expect(out.bodies().last, 'PAT,OK');
      g.act('next', s(2));
      await roll(g);
      g.act('next', s(3));
      await roll(g);
      expect(g.scores, [40]);
      expect(out.bodies().last, 'PAT,FAIL');
      g.act('next', s(4));
      expect(g.result!.won, isTrue); // 40 ≥ 30
      expect(judge.calls.first, ('target_rings', 'A'));
    });

    test('촬영 중(MOVING/STOPPED/JUDGING)에는 진동 패턴을 막음', () {
      final g = VisionGameEngine(ruleFor('target-roll'), out, FakeJudge([]))..start(s(0));
      g.onEvent('A', ev.mov(), s(0));
      out.clear();
      g.patternAll(g.rule.feedback.onEvent);
      g.onEvent('A', ev.stp(), s(1));
      g.patternAll(g.rule.feedback.onWin);
      expect(out.bodies().where(vibrating.contains), isEmpty);
      expect(out.bodies(), ['PAT,CAPTURE']);
    });

    test('RETAKE → 다시 찍기, 그리고 SCORED 뒤 다시 찍으면 결과를 바꿈', () async {
      final judge = FakeJudge([
        {'ok': false, 'retake': 'MARKERS_MISSING', 'hint': '모서리가 안 보여'},
        okZone('target_rings', 'ring_3'),
        okZone('target_rings', 'ring_1'),
      ]);
      final g = VisionGameEngine(ruleFor('target-roll', rounds: 1), out, judge)
        ..start(s(0));
      await roll(g);
      expect(g.phase, 'retake');
      expect(out.said.last, '모서리가 안 보여');
      expect(out.bodies().last, 'PAT,CAPTURE');
      await g.submitPhoto([1]);
      expect(g.scores, [10]);
      g.act('retake', s(5));
      expect(g.phase, 'stopped');
      await g.submitPhoto([1]);
      expect(g.records, hasLength(1));
      expect(g.scores, [30]);
      expect(g.history.last, contains('다시 찍음'));
    });

    test('서버가 안 되면 직접 고르기', () async {
      final g = VisionGameEngine(
          ruleFor('target-roll', rounds: 1), out, _ThrowingJudge())
        ..start(s(0));
      await roll(g);
      expect(g.phase, 'retake');
      g.act('manual', s(2));
      expect(g.actions.map((a) => a.id), contains('zone:ring_2'));
      g.act('zone:ring_2', s(3));
      expect(g.scores, [20]);
      expect(g.records.single.manual, isTrue);
    });

    test('멈춘 뒤 다시 움직이면 MOVING으로', () {
      final g = VisionGameEngine(ruleFor('target-roll'), out, FakeJudge([]))..start(s(0));
      g.onEvent('A', ev.stp(), s(1));
      expect(g.phase, 'stopped');
      g.onEvent('A', ev.mov(), s(2));
      expect(g.phase, 'moving');
    });
  });

  group('CURLING', () {
    test('가장 가까운 돌의 주인이 상대보다 가까운 돌 수만큼', () async {
      // 순서: 1번, 2번, 1번, 2번, 1번, 2번 (stones_per_player 3)
      final dist = [50.0, 80.0, 100.0, 300.0, 200.0, 20.0];
      final judge = FakeJudge([
        for (final d in dist) okZone('target_rings', 'x', x: 400 + d, y: 300),
      ]);
      final g = VisionGameEngine(ruleFor('curling'), out, judge)..start(s(0));
      for (var i = 0; i < dist.length; i++) {
        expect(g.current!.player, i % 2);
        await roll(g);
        g.act('next', s(i + 10.0));
      }
      // 2번 친구 20mm가 가장 가까움, 1번의 최고는 50mm → 2번 1점
      expect(g.result!.scores, [0, 1]);
      expect(g.result!.winners, [1]);
    });

    test('점수 계산 단독 (2번 돌 두 개가 상대보다 가까움)', () {
      final rules = CurlingRules(ruleFor('curling'), 2, Random(0));
      ThrowRecord rec(int p, double d) {
        final plan = ThrowPlan(0, 0, p);
        final l = Landing(x: 400 + d, y: 300);
        return ThrowRecord(plan, l, rules.evaluate(plan, l, const []));
      }

      expect(rules.totals([rec(0, 100), rec(1, 30), rec(1, 60), rec(0, 500)]),
          [0, 2]);
      expect(rules.totals([rec(0, 500), rec(1, 300)]), [0, 0]);
    });
  });

  group('COLOR_CALL', () {
    test('부른 색 칸이면 1점', () async {
      final rule = ruleFor('color-call', params: {'calls': 3});
      final g = VisionGameEngine(rule, out, FakeJudge([]), random: Random(7))
        ..start(s(0));
      final calls = g.rules.plans.map((p) => p.call!).toList();
      expect(calls, hasLength(3));
      for (var i = 1; i < calls.length; i++) {
        expect(calls[i], isNot(calls[i - 1]));
      }
      expect(out.said.first, '${colorNames[calls[0]]} 칸에 굴려!');
      final wrong = colors.firstWhere((c) => c != calls[1]);
      final judge = g.judge as FakeJudge;
      judge.responses.addAll([
        okZone('color_grid', calls[0]),
        okZone('color_grid', wrong),
        okZone('color_grid', calls[2]),
      ]);
      for (var i = 0; i < 3; i++) {
        await roll(g);
        g.act('next', s(i + 10.0));
      }
      expect(g.result!.scores, [2]);
      expect(g.result!.won, isTrue);
    });
  });

  group('BINGO', () {
    test('2명이 번갈아 칸 차지, 한 줄이면 빙고로 끝', () async {
      // 1번: 1,2,3 / 2번: 5, 5(이미 찬 칸), ...
      final cells = ['cell_1', 'cell_5', 'cell_2', 'cell_5', 'cell_3'];
      final g = VisionGameEngine(ruleFor('bingo'), out,
          FakeJudge([for (final c in cells) okZone('grid_3x3', c)]))
        ..start(s(0));
      for (var i = 0; i < cells.length; i++) {
        expect(g.current!.player, i % 2);
        await roll(g);
        g.act('next', s(i + 10.0));
      }
      expect(g.records[3].outcome.success, isFalse); // 이미 찬 칸
      expect(g.records[4].outcome.text, contains('빙고'));
      expect(g.result!.scores, [1, 0]);
      expect(g.result!.winners, [0]);
    });

    test('칸이 다 차거나 최대 횟수면 무승부 판', () {
      final rules = BingoRules(ruleFor('bingo'), 2, Random(0));
      final recs = <ThrowRecord>[];
      // 줄이 안 생기게 채우기: 1번 1,2,6,7,9 / 2번 3,4,5,8
      final order = [1, 3, 2, 4, 6, 5, 7, 8, 9];
      for (final c in order) {
        final plan = rules.next(recs)!;
        final l = Landing(zone: 'cell_$c');
        recs.add(ThrowRecord(plan, l, rules.evaluate(plan, l, recs)));
      }
      expect(rules.boardWinner(recs, 0), -1);
      expect(rules.next(recs), isNull);
      expect(rules.totals(recs), [0, 0]);
    });
  });

  group('GOAL', () {
    test('골 구역이면 1골, 굴리기 규칙에서 던지면 무효', () async {
      final g = VisionGameEngine(
          ruleFor('goal', params: {'shots': 3}),
          out,
          FakeJudge([
            okZone('goal', 'goal'),
            okZone('goal', 'goal'),
            okZone('goal', 'out'),
          ]))
        ..start(s(0));
      await roll(g);
      g.act('next', s(1));
      await roll(g, thrown: true);
      expect(g.records.last.outcome.text, contains('던지면 안 돼'));
      g.act('next', s(2));
      await roll(g);
      g.act('next', s(3));
      expect(g.result!.scores, [1]);
      expect(g.result!.won, isFalse); // 3번 중 2골 필요
    });

    test('allow_throw면 던져 넣어도 골', () {
      final rules = GoalRules(ruleFor('goal', params: {'allow_throw': true}), 1, Random(0));
      final o = rules.evaluate(const ThrowPlan(0, 0, 0),
          const Landing(zone: 'goal', thrown: true), const []);
      expect(o.success, isTrue);
    });
  });
}

class _ThrowingJudge implements VisionJudge {
  @override
  Future<JudgeResult> judge(List<int> jpeg,
          {required String mat, required String ball}) =>
      Future.error(Exception('no server'));
}
