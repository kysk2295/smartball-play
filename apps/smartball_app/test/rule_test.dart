import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartball_app/game/rule.dart';
import 'package:smartball_app/protocol/messages.dart';

import 'fakes.dart';

void main() {
  test('기본 게임 10개가 모두 검사를 통과', () {
    final files = Directory('assets/games')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList();
    expect(files, hasLength(10));
    final types = <GameType>{};
    for (final f in files) {
      final id = f.uri.pathSegments.last.replaceAll('.json', '');
      final rule = Rule.fromJson(gameJson(id));
      types.add(rule.type);
    }
    expect(types, GameType.values.toSet());
  });

  test('앱 자산이 docs/spec/games와 같음', () {
    for (final f in Directory('assets/games').listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      final spec = File('../../docs/spec/games/$name');
      if (!spec.existsSync()) continue; // 저장소 밖에서 돌릴 때
      expect(f.readAsStringSync(), spec.readAsStringSync(), reason: name);
    }
  });

  test('값 읽기', () {
    final r = Rule.fromJson(gameJson('freeze'));
    expect(r.players.turns, Turns.simultaneous);
    expect(r.players.balls, 2);
    expect(r.intParam('hold_s'), 3);
    expect(r.feedback.onWin, BallPattern.ok);
    expect(r.isVision, isFalse);
  });

  group('검사 실패', () {
    List<String> errorsFor(void Function(Map<String, dynamic>) edit,
        [String id = 'shake-10s']) {
      final j = gameJson(id);
      edit(j);
      return validateRuleJson(j);
    }

    test('필수 항목 없음', () {
      expect(errorsFor((j) => j.remove('texts')), contains('texts 없음'));
    });
    test('모르는 항목', () {
      expect(errorsFor((j) => j['bonus'] = 1), contains('모르는 항목 bonus'));
    });
    test('범위 밖 params', () {
      expect(errorsFor((j) => j['params']['time_s'] = 99),
          contains('params.time_s: 5~30 정수여야 함'));
    });
    test('다른 종류의 params', () {
      expect(errorsFor((j) => j['params']['hold_s'] = 3),
          contains('params에 모르는 항목 hold_s'));
    });
    test('mode가 game_type과 다름', () {
      expect(errorsFor((j) => j['mode'] = 'VISION'),
          contains('SHAKE_COUNT의 mode는 SENSOR'));
    });
    test('fuse_min_s > fuse_max_s', () {
      expect(
          errorsFor((j) {
            j['params']['fuse_min_s'] = 50;
            j['params']['fuse_max_s'] = 20;
          }, 'bomb-pass'),
          contains('fuse_min_s ≤ fuse_max_s 여야 함'));
    });
    test('VISION은 공 1개 번갈아만', () {
      expect(errorsFor((j) => j['players']['balls'] = 2, 'goal'),
          contains('VISION은 공 1개 ALTERNATE만'));
    });
    test('문구 60자 초과·패턴 이름', () {
      final e = errorsFor((j) {
        j['texts']['win'] = '가' * 61;
        j['feedback']['on_win'] = 'PARTY';
      });
      expect(e, containsAll(['texts.win는 60자 이하', 'feedback.on_win 패턴 이름']));
    });
    test('fromJson은 예외', () {
      final j = gameJson('goal')..['schema'] = 'smartball.rule/2';
      expect(() => Rule.fromJson(j), throwsA(isA<RuleFormatException>()));
    });
  });
}
