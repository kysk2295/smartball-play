// "AI가 바꾼 것" 칩 (POST /rules/edit의 changes). 순수 Dart.

import 'rule.dart';

class RuleChange {
  const RuleChange(this.field, this.from, this.to);
  final String field;
  final Object? from, to;

  static List<RuleChange> listFromJson(Object? j) => [
        if (j is List)
          for (final c in j)
            if (c is Map && c['field'] is String)
              RuleChange(c['field'] as String, c['from'], c['to']),
      ];
}

String _v(Object? v) => switch (v) {
      true => '켜기',
      false => '끄기',
      'EASY' => '쉽게',
      'NORMAL' => '보통',
      'HARD' => '어렵게',
      'MAX_RPM' => '빠르기',
      'TURNS' => '바퀴 수',
      List() => v.join('·'),
      _ => '$v',
    };

/// 바뀐 항목을 아이에게 보일 짧은 칩 글자로. 같은 묶음(시간 min/max)은 하나로.
List<String> changeChips(List<RuleChange> changes, Rule after) {
  final out = <String>[];
  void add(String s) {
    if (!out.contains(s)) out.add(s);
  }

  for (final c in changes) {
    final f = c.field;
    switch (f) {
      case 'params.fuse_min_s' || 'params.fuse_max_s':
        add('시간 ${after.params['fuse_min_s']}~${after.params['fuse_max_s']}초');
      case 'params.tick_speedup':
        add(c.to == true ? '째깍 빨라짐' : '째깍 일정');
      case 'params.time_s' || 'params.time_limit_s' || 'params.play_s':
        add('시간 ${_v(c.to)}초');
      case 'params.hold_s':
        add('버티기 ${_v(c.to)}초');
      case 'params.target_count':
        add('목표 ${_v(c.to)}번');
      case 'params.points':
        add('점수 ${_v(c.to)}');
      case 'params.tolerance' || 'params.impact_level':
        add('난이도 ${_v(c.to)}');
      case 'players.count':
        add('인원 ${_v(c.to)}명');
      case 'players.balls':
        add('공 ${_v(c.to)}개');
      case 'rounds':
        add('${_v(c.to)}판');
      case 'game_type':
        add(GameType.fromCode(c.to)?.label ?? '게임 바꿈');
      case 'title':
        add('“${_v(c.to)}”');
      default:
        if (f.startsWith('texts.')) {
          add('이야기 바꿈');
        } else if (f.startsWith('params.')) {
          add('${f.substring(7)} ${_v(c.to)}');
        } else if (f.startsWith('feedback.')) {
          add('공 반응 바꿈');
        }
    }
  }
  return out;
}

/// 규칙 카드의 짧은 설명 줄 ("3명 · 공 1개 · 3판").
List<String> ruleFacts(Rule r) => [
      '${r.players.count}명',
      '공 ${r.players.balls}개',
      '${r.rounds}판',
    ];

/// 규칙 카드의 글머리표 (game_type별 고정 설명 + 값).
List<String> ruleBullets(Rule r) {
  final p = r.params;
  return switch (r.type) {
    GameType.shakeCount => [
        '${p['time_s']}초 안에 공을 ${p['target_count']}번 흔들어요',
        '흔들 때마다 공이 톡 진동해요',
        if (r.players.count > 1) '번갈아 하고 많이 흔든 사람이 이겨요',
      ],
    GameType.bombPass => [
        '공을 받으면 바로 다음 친구에게 넘겨요',
        '${p['fuse_min_s']}~${p['fuse_max_s']}초 사이 언젠가 “펑!”',
        if (p['tick_speedup'] == true) '째깍 진동이 점점 빨라져요',
        '펑 했을 때 공을 든 사람이 한 번 짐',
      ],
    GameType.freeze => [
        '음악이 나오는 ${p['play_s']}초 동안 신나게 움직여요',
        '“멈춰!” 하면 ${p['hold_s']}초 동안 꼼짝 마',
        '공이 흔들리면 탈락',
      ],
    GameType.spinTop => [
        '공을 팽이처럼 돌려요',
        p['measure'] == 'TURNS' ? '많이 돈 바퀴 수로 겨뤄요' : '가장 빠른 rpm으로 겨뤄요',
        '한 사람에 ${p['attempts']}번씩',
      ],
    GameType.eggDelivery => [
        '공은 달걀! 살금살금 옮겨요',
        '${p['time_limit_s']}초 안에 ${p['legs']}번 배달',
        '쿵 하면 깨져요',
      ],
    GameType.targetRoll => [
        '과녁 매트에 공을 굴려요',
        '가운데 ${(p['points'] as List)[0]} · 둘레 ${(p['points'] as List)[1]} · 바깥 ${(p['points'] as List)[2]}점',
        '공이 멈추면 카메라가 바로 판정',
      ],
    GameType.curling => [
        '번갈아 공을 굴려 가운데에 가깝게',
        '한 사람에 ${p['stones_per_player']}번씩',
        '가장 가까운 공의 주인이 점수',
      ],
    GameType.colorCall => [
        '공이 부르는 색 칸에 굴려요',
        '모두 ${p['calls']}번 불러요',
        '맞히면 1점',
      ],
    GameType.bingo => [
        '3×3 칸에 굴려서 칸을 차지해요',
        '${p['lines_to_win']}줄을 먼저 만들면 빙고!',
        '이미 찬 칸이면 다시 굴려요',
      ],
    GameType.goal => [
        '출발선에서 골대로 굴려요',
        '${p['shots']}번 차기',
        p['allow_throw'] == true ? '던져 넣어도 골' : '던지면 무효, 굴려야 해요',
      ],
  };
}
