// 규칙 JSON `smartball.rule/1` (명세 §2). 순수 Dart.

import '../protocol/messages.dart';

enum GameType {
  shakeCount('SHAKE_COUNT', '흔들기 챌린지', false),
  bombPass('BOMB_PASS', '폭탄 돌리기', false),
  freeze('FREEZE', '얼음 땡', false),
  spinTop('SPIN_TOP', '팽이 왕', false),
  eggDelivery('EGG_DELIVERY', '살금살금 배달', false),
  targetRoll('TARGET_ROLL', '타깃 굴리기', true),
  curling('CURLING', '컬링', true),
  colorCall('COLOR_CALL', '색 칸 맞히기', true),
  bingo('BINGO', '빙고', true),
  goal('GOAL', '골대 넣기', true);

  const GameType(this.code, this.label, this.isVision);
  final String code;
  final String label;
  final bool isVision;

  static GameType? fromCode(Object? code) {
    for (final t in values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

enum Turns { alternate, simultaneous }

class RuleFormatException implements Exception {
  RuleFormatException(this.errors);
  final List<String> errors;
  @override
  String toString() => '규칙 JSON 오류: ${errors.join(', ')}';
}

class Players {
  const Players(this.count, this.balls, this.turns);
  final int count;
  final int balls;
  final Turns turns;
}

class RuleTexts {
  const RuleTexts(this.intro, this.win, this.lose, this.roundStart);
  final String intro, win, lose;
  final String? roundStart;
}

class RuleFeedback {
  const RuleFeedback(this.onEvent, this.onWin, this.onLose);
  final BallPattern onEvent, onWin, onLose;
}

class Rule {
  Rule._(this.json, this.id, this.title, this.type, this.players, this.rounds,
      this.params, this.texts, this.feedback);

  final Map<String, dynamic> json;
  final String id;
  final String title;
  final GameType type;
  final Players players;
  final int rounds;
  final Map<String, dynamic> params;
  final RuleTexts texts;
  final RuleFeedback feedback;

  bool get isVision => type.isVision;

  int intParam(String k) => params[k] as int;
  String strParam(String k) => params[k] as String;
  bool boolParam(String k) => params[k] as bool;

  /// JSON을 읽고 스키마의 필수 항목·범위를 검사한다. 틀리면 [RuleFormatException].
  factory Rule.fromJson(Map<String, dynamic> j) {
    final errors = validateRuleJson(j);
    if (errors.isNotEmpty) throw RuleFormatException(errors);
    final p = j['players'] as Map<String, dynamic>;
    final t = j['texts'] as Map<String, dynamic>;
    final f = j['feedback'] as Map<String, dynamic>;
    return Rule._(
      j,
      j['id'] as String,
      j['title'] as String,
      GameType.fromCode(j['game_type'])!,
      Players(p['count'] as int, p['balls'] as int,
          p['turns'] == 'SIMULTANEOUS' ? Turns.simultaneous : Turns.alternate),
      j['rounds'] as int,
      Map<String, dynamic>.from(j['params'] as Map),
      RuleTexts(t['intro'] as String, t['win'] as String, t['lose'] as String,
          t['round_start'] as String?),
      RuleFeedback(BallPattern.fromCode(f['on_event'])!,
          BallPattern.fromCode(f['on_win'])!, BallPattern.fromCode(f['on_lose'])!),
    );
  }
}

/// 값 하나의 허용 범위.
sealed class _Spec {
  const _Spec();
  String? check(Object? v);
}

class _Int extends _Spec {
  const _Int(this.min, this.max);
  final int min, max;
  @override
  String? check(Object? v) =>
      v is int && v >= min && v <= max ? null : '$min~$max 정수여야 함';
}

class _Enum extends _Spec {
  const _Enum(this.values);
  final List<Object> values;
  @override
  String? check(Object? v) =>
      values.contains(v) ? null : '${values.join('/')} 중 하나여야 함';
}

class _Bool extends _Spec {
  const _Bool();
  @override
  String? check(Object? v) => v is bool ? null : 'true/false여야 함';
}

class _Points extends _Spec {
  const _Points();
  @override
  String? check(Object? v) => v is List &&
          v.length == 3 &&
          v.every((e) => e is int && e >= 0 && e <= 100)
      ? null
      : '0~100 정수 3개여야 함';
}

const _paramSpecs = <GameType, Map<String, _Spec>>{
  GameType.shakeCount: {'time_s': _Int(5, 30), 'target_count': _Int(3, 30)},
  GameType.bombPass: {
    'fuse_min_s': _Int(10, 60),
    'fuse_max_s': _Int(10, 60),
    'tick_speedup': _Bool(),
  },
  GameType.freeze: {
    'play_s': _Int(5, 20),
    'hold_s': _Int(2, 10),
    'hold_step_s': _Int(0, 3),
    'tolerance': _Enum(['EASY', 'NORMAL', 'HARD']),
  },
  GameType.spinTop: {
    'measure': _Enum(['MAX_RPM', 'TURNS']),
    'attempts': _Int(1, 3),
  },
  GameType.eggDelivery: {
    'impact_level': _Enum(['EASY', 'NORMAL', 'HARD']),
    'time_limit_s': _Int(10, 120),
    'legs': _Int(1, 4),
  },
  GameType.targetRoll: {'mat': _Enum(['target_rings']), 'points': _Points()},
  GameType.curling: {
    'mat': _Enum(['target_rings']),
    'stones_per_player': _Int(1, 4),
  },
  GameType.colorCall: {'mat': _Enum(['color_grid']), 'calls': _Int(3, 10)},
  GameType.bingo: {'mat': _Enum(['grid_3x3']), 'lines_to_win': _Int(1, 3)},
  GameType.goal: {
    'mat': _Enum(['goal']),
    'shots': _Int(3, 10),
    'allow_throw': _Bool(),
  },
};

const _patterns = ['OK', 'FAIL', 'TICK', 'BOOM', 'GO', 'CAPTURE'];
const _topKeys = {
  'schema', 'id', 'title', 'game_type', 'mode', 'players', 'rounds', //
  'params', 'texts', 'feedback',
};

/// 스키마 검사(필수 항목, 모르는 항목, 범위) + 의미 검사(min ≤ max, mode 일치).
List<String> validateRuleJson(Map<String, dynamic> j) {
  final e = <String>[];
  for (final k in _topKeys) {
    if (!j.containsKey(k)) e.add('$k 없음');
  }
  for (final k in j.keys) {
    if (!_topKeys.contains(k)) e.add('모르는 항목 $k');
  }
  if (e.isNotEmpty) return e;

  if (j['schema'] != 'smartball.rule/1') e.add('schema가 smartball.rule/1이 아님');
  final id = j['id'];
  if (id is! String || !RegExp(r'^[a-z0-9-]{1,40}$').hasMatch(id)) {
    e.add('id 형식');
  }
  final title = j['title'];
  if (title is! String || title.length > 30) e.add('title은 30자 이하');
  final type = GameType.fromCode(j['game_type']);
  if (type == null) e.add('game_type 모름: ${j['game_type']}');
  final mode = j['mode'];
  if (mode != 'SENSOR' && mode != 'VISION') e.add('mode는 SENSOR/VISION');
  if (type != null && mode != (type.isVision ? 'VISION' : 'SENSOR')) {
    e.add('${type.code}의 mode는 ${type.isVision ? 'VISION' : 'SENSOR'}');
  }
  final rounds = j['rounds'];
  if (rounds is! int || rounds < 1 || rounds > 5) e.add('rounds는 1~5');

  final p = j['players'];
  if (p is! Map) {
    e.add('players는 객체');
  } else {
    final c = p['count'], b = p['balls'], t = p['turns'];
    if (c is! int || c < 1 || c > 4) e.add('players.count는 1~4');
    if (b is! int || b < 1 || b > 2) e.add('players.balls는 1~2');
    if (t != 'ALTERNATE' && t != 'SIMULTANEOUS') {
      e.add('players.turns는 ALTERNATE/SIMULTANEOUS');
    }
    for (final k in p.keys) {
      if (!const {'count', 'balls', 'turns'}.contains(k)) {
        e.add('players에 모르는 항목 $k');
      }
    }
    if (mode == 'VISION' && (t != 'ALTERNATE' || b != 1)) {
      e.add('VISION은 공 1개 ALTERNATE만');
    }
  }

  final texts = j['texts'];
  if (texts is! Map) {
    e.add('texts는 객체');
  } else {
    for (final k in const ['intro', 'win', 'lose']) {
      if (texts[k] is! String) e.add('texts.$k 없음');
    }
    for (final entry in texts.entries) {
      const allowed = {'intro', 'win', 'lose', 'round_start'};
      if (!allowed.contains(entry.key)) e.add('texts에 모르는 항목 ${entry.key}');
      final v = entry.value;
      if (v is String && v.length > 60) e.add('texts.${entry.key}는 60자 이하');
    }
  }

  final fb = j['feedback'];
  if (fb is! Map) {
    e.add('feedback은 객체');
  } else {
    for (final k in const ['on_event', 'on_win', 'on_lose']) {
      if (!_patterns.contains(fb[k])) e.add('feedback.$k 패턴 이름');
    }
    for (final k in fb.keys) {
      if (!const {'on_event', 'on_win', 'on_lose'}.contains(k)) {
        e.add('feedback에 모르는 항목 $k');
      }
    }
  }

  final params = j['params'];
  if (params is! Map) {
    e.add('params는 객체');
  } else if (type != null) {
    final specs = _paramSpecs[type]!;
    for (final s in specs.entries) {
      if (!params.containsKey(s.key)) {
        e.add('params.${s.key} 없음');
        continue;
      }
      final why = s.value.check(params[s.key]);
      if (why != null) e.add('params.${s.key}: $why');
    }
    for (final k in params.keys) {
      if (!specs.containsKey(k)) e.add('params에 모르는 항목 $k');
    }
    if (type == GameType.bombPass &&
        params['fuse_min_s'] is int &&
        params['fuse_max_s'] is int &&
        (params['fuse_min_s'] as int) > (params['fuse_max_s'] as int)) {
      e.add('fuse_min_s ≤ fuse_max_s 여야 함');
    }
  }
  return e;
}
