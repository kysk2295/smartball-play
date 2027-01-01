import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartball_app/game/engine.dart';
import 'package:smartball_app/game/sensor_games.dart';

import 'fakes.dart';

void main() {
  late FakeOutput out;
  late Ev ev;
  setUp(() {
    out = FakeOutput();
    ev = Ev();
  });

  group('SHAKE_COUNT', () {
    test('혼자: 10초 안에 5번이면 바로 성공', () {
      final g = ShakeCountEngine(ruleFor('shake-10s'), out)..start(s(0));
      expect(out.bodies(), ['MODE,GAME']);
      expect(g.actions.single.id, 'start');
      g.act('start', s(0));
      expect(g.remaining, s(10));
      for (var i = 1; i <= 4; i++) {
        g.onEvent('A', ev.shk(), s(i));
      }
      expect(g.finished, isFalse);
      expect(out.bodies().where((b) => b == 'PAT,TICK'), hasLength(4));
      g.onEvent('A', ev.shk(), s(5));
      expect(g.finished, isTrue);
      expect(g.result!.won, isTrue);
      expect(out.bodies().last, 'PAT,OK');
      expect(out.said.last, '성공!');
    });

    test('혼자: 시간이 다 되면 실패', () {
      final g = ShakeCountEngine(ruleFor('shake-10s'), out)..start(s(0));
      g.act('start', s(0));
      g.onEvent('A', ev.shk(), s(1));
      g.tick(s(9.9));
      expect(g.finished, isFalse);
      g.tick(s(10));
      expect(g.result!.won, isFalse);
      expect(out.bodies().last, 'PAT,FAIL');
    });

    test('번갈아 2명: 흔든 횟수 기록 비교', () {
      final g = ShakeCountEngine(ruleFor('shake-10s', players: {'count': 2}), out)
        ..start(s(0));
      g.act('start', s(0));
      for (var i = 0; i < 7; i++) {
        g.onEvent('A', ev.shk(), s(1));
      }
      expect(g.finished, isFalse); // 여럿이면 목표에 닿아도 시간까지 계속
      g.tick(s(10));
      expect(g.turnIndex, 1);
      g.act('start', s(20));
      for (var i = 0; i < 3; i++) {
        g.onEvent('A', ev.shk(), s(21));
      }
      g.tick(s(30));
      expect(g.result!.scores, [7, 3]);
      expect(g.result!.winners, [0]);
    });

    test('공 2개 동시: 먼저 목표에 닿은 사람', () {
      final g = ShakeCountEngine(
          ruleFor('shake-10s',
              players: {'count': 2, 'balls': 2, 'turns': 'SIMULTANEOUS'}),
          out)
        ..start(s(0));
      g.act('start', s(0));
      for (var i = 0; i < 4; i++) {
        g.onEvent('A', ev.shk(), s(1));
        g.onEvent('B', ev.shk(), s(1));
      }
      g.onEvent('B', ev.shk(), s(2));
      expect(g.result!.winners, [1]);
      expect(out.bodies('B').where((b) => b == 'PAT,TICK'), hasLength(5));
    });

    test('차례 시작 전 흔들기는 안 셈', () {
      final g = ShakeCountEngine(ruleFor('shake-10s'), out)..start(s(0));
      g.onEvent('A', ev.shk(), s(0));
      g.act('start', s(1));
      expect(g.detail, contains('0번'));
    });
  });

  group('BOMB_PASS', () {
    test('터지면 BOOM, 누가 들고 있었는지 고름', () {
      final g = BombPassEngine(ruleFor('bomb-pass', rounds: 2), out,
          random: Random(1))
        ..start(s(0));
      g.act('start', s(0));
      final fuse = g.fuse;
      expect(fuse, greaterThanOrEqualTo(s(15)));
      expect(fuse, lessThanOrEqualTo(s(40)));
      g.tick(s(0));
      expect(out.bodies().last, 'PAT,TICK');
      g.tick(fuse - s(0.01));
      expect(g.phase, 'play');
      g.tick(fuse);
      expect(g.phase, 'pick');
      expect(out.bodies().last, 'PAT,BOOM');
      expect(out.said.last, '펑! 폭탄이 터졌어!');
      expect(g.actions.map((a) => a.id), ['pick:0', 'pick:1']);
      g.act('pick:1', fuse + s(1));
      // 2라운드
      g.act('start', s(100));
      g.tick(s(100) + g.fuse);
      g.act('pick:1', s(200));
      expect(g.result!.scores, [2, 0]);
      expect(g.result!.winners, [0]);
    });

    test('째깍은 점점 빨라지고, 오래 들고 있으면 더 빨라짐', () {
      final g = BombPassEngine(ruleFor('bomb-pass'), out, random: Random(2))
        ..start(s(0));
      g.act('start', s(0));
      g.tick(s(0));
      final early = g.tickIntervalMs();
      g.onEvent('A', ev.mov(), s(10));
      g.tick(s(12));
      final later = g.tickIntervalMs();
      expect(later, lessThan(early));
      g.tick(s(12) + BombPassEngine.holdTooLong + s(0.1));
      expect(g.tickIntervalMs(), lessThan(later));
    });

    test('tick_speedup=false면 간격 일정', () {
      final g = BombPassEngine(
          ruleFor('bomb-pass', params: {'tick_speedup': false}), out,
          random: Random(3))
        ..start(s(0));
      g.act('start', s(0));
      g.onEvent('A', ev.mov(), s(9));
      g.tick(s(10));
      expect(g.tickIntervalMs(), 1500);
    });
  });

  group('FREEZE', () {
    test('공 2개: 음악 → 멈춰 → B가 움직이면 탈락', () {
      final g = FreezeEngine(ruleFor('freeze', rounds: 1), out)..start(s(0));
      g.act('start', s(0));
      expect(g.phase, 'music');
      expect(g.remaining, s(10));
      g.onEvent('B', ev.sbr(100), s(5)); // 음악 중 흔들림은 무시
      g.tick(s(10));
      expect(g.phase, 'hold');
      expect(out.bodies('A'), containsAllInOrder(['PAT,GO', 'ARM,SBR']));
      expect(out.bodies('B'), containsAllInOrder(['PAT,GO', 'ARM,SBR']));
      expect(g.remaining, s(3)); // hold_s 3 + step 1 × 0라운드
      g.onEvent('B', ev.sbr(1500), s(11.5));
      expect(out.bodies('B').last, 'PAT,FAIL');
      g.tick(s(13));
      expect(g.result!.scores, [1, 0]);
      expect(g.result!.winners, [0]);
    });

    test('멈춘 직후(봐주는 시간)의 흔들림은 다시 ARM', () {
      final g = FreezeEngine(ruleFor('freeze', rounds: 1), out)..start(s(0));
      g.act('start', s(0));
      g.tick(s(10));
      out.clear();
      g.onEvent('A', ev.sbr(200), s(10.3)); // NORMAL = 0.8초
      expect(out.bodies('A'), ['ARM,SBR']);
      g.tick(s(13));
      expect(g.result!.scores, [1, 1]);
    });

    test('라운드마다 버티는 시간 증가, 둘 다 탈락하면 바로 다음 차례', () {
      final g = FreezeEngine(ruleFor('freeze'), out)..start(s(0));
      expect(g.holdSecondsFor(0), 3);
      expect(g.holdSecondsFor(2), 5);
      g.act('start', s(0));
      g.tick(s(10));
      g.onEvent('A', ev.sbr(1000), s(11));
      g.onEvent('B', ev.sbr(1000), s(11));
      expect(g.turnIndex, 1);
      expect(g.phase, 'ready');
    });

    test('혼자 번갈아: 절반 이상 버티면 성공', () {
      final g = FreezeEngine(
          ruleFor('freeze',
              players: {'count': 1, 'balls': 1, 'turns': 'ALTERNATE'}),
          out)
        ..start(s(0));
      var t = 0.0;
      for (final breaks in [false, true, false]) {
        g.act('start', s(t));
        g.tick(s(t += 10));
        if (breaks) g.onEvent('A', ev.sbr(2000), s(t + 2));
        g.tick(s(t += 10));
      }
      expect(g.result!.scores, [2]);
      expect(g.result!.won, isTrue);
    });
  });

  group('SPIN_TOP', () {
    test('번갈아 2명 × 2번: 가장 많이 돈 바퀴', () {
      final g = SpinTopEngine(ruleFor('spin-top'), out)..start(s(0));
      expect(g.turns, hasLength(4));
      final spins = [(200, 5), (180, 9), (250, 7), (100, 2)];
      for (final (rpm, turns) in spins) {
        g.act('start', s(0));
        expect(out.bodies().last, 'ARM,SPN');
        g.onEvent('A', ev.spn(rpm, turns), s(1));
      }
      expect(g.result!.scores, [9, 7]);
      expect(g.result!.winners, [0]);
    });

    test('MAX_RPM 기준, 못 돌리면 건너뛰기, 시간 초과', () {
      final g = SpinTopEngine(
          ruleFor('spin-top', params: {'measure': 'MAX_RPM', 'attempts': 1}),
          out)
        ..start(s(0));
      g.act('start', s(0));
      g.act('skip', s(1));
      g.act('start', s(2));
      g.tick(s(2) + SpinTopEngine.spinTimeout);
      expect(g.result!.scores, [0, 0]);
      expect(g.result!.winners, isEmpty);
    });

    test('공 2개 동시', () {
      final g = SpinTopEngine(
          ruleFor('spin-top',
              params: {'attempts': 1},
              players: {'count': 2, 'balls': 2, 'turns': 'SIMULTANEOUS'}),
          out)
        ..start(s(0));
      g.act('start', s(0));
      g.onEvent('B', ev.spn(300, 12), s(1));
      expect(g.finished, isFalse);
      g.onEvent('A', ev.spn(150, 4), s(2));
      expect(g.result!.winners, [1]);
    });
  });

  group('EGG_DELIVERY', () {
    test('팀 이어달리기: MOV→STP 두 번이면 배달 성공', () {
      final g = EggDeliveryEngine(ruleFor('egg-delivery'), out)..start(s(0));
      expect(g.names, ['우리 팀']);
      g.act('start', s(0));
      g.onEvent('A', ev.mov(), s(1));
      g.onEvent('A', ev.imp(1.2), s(2)); // NORMAL 2g 미만은 괜찮음
      g.onEvent('A', ev.stp(), s(5));
      expect(g.detail, contains('1/2'));
      g.onEvent('A', ev.stp(), s(6)); // MOV 없이 STP는 안 셈
      g.onEvent('A', ev.mov(), s(7));
      g.onEvent('A', ev.stp(), s(10));
      expect(g.result!.won, isTrue);
      expect(out.bodies().last, 'PAT,OK');
    });

    test('IMP g 값으로 거름: EASY 3.0 / NORMAL 2.0 / HARD 1.5', () {
      for (final (level, under, over) in [
        ('EASY', 2.9, 3.0),
        ('NORMAL', 1.9, 2.0),
        ('HARD', 1.5, 1.5),
      ]) {
        final g = EggDeliveryEngine(
            ruleFor('egg-delivery', params: {'impact_level': level}), out)
          ..start(s(0));
        g.act('start', s(0));
        if (level != 'HARD') {
          g.onEvent('A', ev.imp(under), s(1)); // 공은 1.5g 이상이면 보냄
          expect(g.finished, isFalse, reason: '$level $under');
        }
        g.onEvent('A', ev.imp(over), s(2));
        expect(g.result?.won, isFalse, reason: '$level $over');
      }
    });

    test('세게 부딪히면 깨짐', () {
      final g = EggDeliveryEngine(ruleFor('egg-delivery'), out)..start(s(0));
      g.act('start', s(0));
      g.onEvent('A', ev.mov(), s(1));
      g.onEvent('A', ev.imp(2.0), s(2));
      expect(g.result!.won, isFalse);
      expect(out.said, contains('쨍그랑! 달걀이 깨졌어!'));
    });

    test('시간 초과, 수동 배달 버튼, HARD 기준', () {
      final g = EggDeliveryEngine(
          ruleFor('egg-delivery',
              params: {'impact_level': 'HARD', 'legs': 2}, rounds: 2),
          out)
        ..start(s(0));
      g.act('start', s(0));
      g.act('leg:0', s(3));
      g.tick(s(40));
      expect(g.turnIndex, 1);
      g.act('start', s(50));
      g.onEvent('A', ev.imp(1.6), s(51));
      expect(g.result!.scores, [0]);
      expect(g.result!.won, isFalse);
    });

    test('공 2개 동시: 먼저 다 배달한 쪽', () {
      final g = EggDeliveryEngine(
          ruleFor('egg-delivery',
              params: {'legs': 1},
              players: {'count': 2, 'balls': 2, 'turns': 'SIMULTANEOUS'}),
          out)
        ..start(s(0));
      g.act('start', s(0));
      g.onEvent('A', ev.mov(), s(1));
      g.onEvent('B', ev.mov(), s(1));
      g.onEvent('B', ev.stp(), s(4));
      expect(g.result!.winners, [1]);
    });
  });

  test('모든 센서 게임: finish 결과 형태', () {
    for (final id in ['shake-10s', 'bomb-pass', 'freeze', 'spin-top', 'egg-delivery']) {
      final r = ruleFor(id);
      final GameEngine g = switch (id) {
        'shake-10s' => ShakeCountEngine(r, out),
        'bomb-pass' => BombPassEngine(r, out),
        'freeze' => FreezeEngine(r, out),
        'spin-top' => SpinTopEngine(r, out),
        _ => EggDeliveryEngine(r, out),
      };
      g.start(s(0));
      expect(g.phase, 'ready', reason: id);
      expect(g.turns, isNotEmpty, reason: id);
      g.dispose();
    }
  });
}
