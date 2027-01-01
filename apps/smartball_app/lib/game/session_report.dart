// 한 판 결과 기록 (백엔드 설계 §3-1의 모양). 순수 Dart.
//
// "최고 기록" 기준(metric)은 앱이 정한다. 저장소가 바뀌어도(기기/서버) 이 모양을 쓴다.

import 'dart:math' as math;

import 'engine.dart';
import 'rule.dart';
import 'sensor_games.dart';
import 'vision_game.dart';
import 'vision_scoring.dart';

class Metric {
  const Metric(this.key, this.value, this.unit, this.higherIsBetter);
  final String key;
  final num value;
  final String unit;
  final bool higherIsBetter;

  bool beats(num other) => higherIsBetter ? value > other : value < other;

  /// 화면에 보일 글 (예: "10초 7번", "8초 버팀").
  String get label {
    final v = value is double && value != value.roundToDouble()
        ? (value as double).toStringAsFixed(1)
        : '${value.round()}';
    final m = RegExp(r'^shakes_in_(\d+)s$').firstMatch(key);
    if (m != null) return '${m.group(1)}초 $v번';
    return switch (key) {
      'hold_s' => '$v초 버팀',
      'delivery_s' => '$v초',
      'closest_mm' => '${(value / 10).toStringAsFixed(1)}cm',
      'throws_to_bingo' => '$v번 만에',
      _ => '$v$unit',
    };
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'value': value,
        'unit': unit,
        'higher_is_better': higherIsBetter
      };

  static Metric? fromJson(Object? j) {
    if (j is! Map) return null;
    return Metric('${j['key']}', j['value'] as num, '${j['unit']}',
        j['higher_is_better'] == true);
  }
}

class PlayerResult {
  const PlayerResult(this.slot, this.name, this.score, this.won,
      {this.profileId, this.metric});
  final int slot; // 1부터
  final String name;
  final num score;
  final bool won;

  /// 닉네임 id (고르지 않았으면 null).
  final String? profileId;
  final Metric? metric;

  Map<String, dynamic> toJson() => {
        'slot': slot,
        'profile_id': profileId,
        'name': name,
        'score': score,
        'result': won ? 'WIN' : 'LOSE',
        'metric': metric?.toJson(),
      };

  static PlayerResult fromJson(Map j) => PlayerResult(
        (j['slot'] as num?)?.toInt() ?? 1,
        '${j['name'] ?? ''}',
        (j['score'] as num?) ?? 0,
        j['result'] == 'WIN',
        profileId: j['profile_id'] as String?,
        metric: Metric.fromJson(j['metric']),
      );
}

class SessionReport {
  const SessionReport({
    required this.id,
    required this.gameRef,
    required this.title,
    required this.gameType,
    required this.mode,
    required this.startedAt,
    required this.endedAt,
    required this.rounds,
    required this.players,
  });

  /// 앱이 만든 UUID (다시 보내도 중복 안 됨).
  final String id;

  /// `catalog:<rule id>` 또는 `mine:<id>`.
  final String gameRef;
  final String title;
  final GameType gameType;
  final String mode;
  final DateTime startedAt, endedAt;
  final int rounds;
  final List<PlayerResult> players;

  /// 사람들 중 가장 좋은 기록 (결과 화면 "새 기록!" 글).
  Metric? get bestMetric {
    Metric? best;
    for (final p in players) {
      final m = p.metric;
      if (m != null && (best == null || m.beats(best.value))) best = m;
    }
    return best;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'game_ref': gameRef,
        'title': title,
        'game_type': gameType.code,
        'mode': mode,
        'started_at': startedAt.toUtc().toIso8601String(),
        'ended_at': endedAt.toUtc().toIso8601String(),
        'rounds': rounds,
        'players': [for (final p in players) p.toJson()],
      };
}

num _round1(num v) => (v * 10).round() / 10;

/// game_type별 최고 기록 값 (설계 표). [player]의 기록, 없으면 null.
Metric? metricFor(GameEngine e, int player) {
  final rule = e.rule;
  switch (e) {
    case ShakeCountEngine():
      final c = e.bestCounts[player];
      return c == null ? null : Metric('shakes_in_${e.timeS}s', c, '번', true);
    case FreezeEngine():
      final ms = e.bestHoldMs[player];
      return ms == null
          ? null
          : Metric('hold_s', _round1(ms / 1000), '초', true);
    case SpinTopEngine():
      final v = e.scores[player];
      if (v <= 0) return null;
      return e.byRpm
          ? Metric('max_rpm', v, 'rpm', true)
          : Metric('turns', v, '바퀴', true);
    case EggDeliveryEngine():
      final ms = e.bestDeliveryMs[player];
      return ms == null
          ? null
          : Metric('delivery_s', _round1(ms / 1000), '초', false);
    case BombPassEngine():
      return null;
    case VisionGameEngine():
      final recs = [
        for (final r in e.records)
          if (r.plan.player == player) r
      ];
      switch (rule.type) {
        case GameType.targetRoll:
          return Metric('score', e.scores[player], '점', true);
        case GameType.curling:
          final ds = [
            for (final r in recs)
              if (r.outcome.distance != null) r.outcome.distance!
          ];
          return ds.isEmpty
              ? null
              : Metric('closest_mm', ds.reduce(math.min).round(), 'mm', false);
        case GameType.colorCall:
          return Metric('hits', e.scores[player], '번', true);
        case GameType.bingo:
          final rules = e.rules as BingoRules;
          int? fewest;
          for (var b = 0; b < rule.rounds; b++) {
            if (rules.boardWinner(e.records, b) != player) continue;
            final n = recs.where((r) => r.plan.round == b).length;
            if (fewest == null || n < fewest) fewest = n;
          }
          return fewest == null
              ? null
              : Metric('throws_to_bingo', fewest, '번', false);
        case GameType.goal:
          return Metric('goals', e.scores[player], '골', true);
        default:
          return null;
      }
    default:
      return null;
  }
}

/// 무작위 UUID v4.
String newUuid([math.Random? random]) {
  final r = random ?? math.Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

SessionReport buildReport(GameEngine e,
    {required DateTime startedAt,
    required DateTime endedAt,
    String? myGameId,
    List<String?> profileIds = const [],
    String? id}) {
  final r = e.result;
  final winners = r?.winners ?? const <int>[];
  return SessionReport(
    id: id ?? newUuid(),
    gameRef: myGameId != null ? 'mine:$myGameId' : 'catalog:${e.rule.id}',
    title: e.rule.title,
    gameType: e.rule.type,
    mode: e.rule.isVision ? 'VISION' : 'SENSOR',
    startedAt: startedAt,
    endedAt: endedAt,
    rounds: e.rule.rounds,
    players: [
      for (var i = 0; i < e.names.length; i++)
        PlayerResult(
          i + 1,
          e.names[i],
          e.scores[i],
          e.names.length == 1 || e.isTeam
              ? (r?.won ?? false)
              : winners.contains(i),
          profileId: i < profileIds.length ? profileIds[i] : null,
          metric: metricFor(e, i),
        ),
    ],
  );
}
