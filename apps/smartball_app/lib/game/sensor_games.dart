// 센서 게임 5종 (docs/games/센서게임_5종.md). 순수 Dart.

import 'dart:math' show max;

import '../protocol/messages.dart';
import 'engine.dart';

extension on Duration {
  Duration plusMs(int ms) => this + Duration(milliseconds: ms);
}

mixin _TurnHelpers on GameEngine {
  bool get lastTurn => turnIndex == turns.length - 1;

  Iterable<String> slotsOf(int player) =>
      turn.slotPlayer.entries.where((e) => e.value == player).map((e) => e.key);

  void patternPlayer(int player, BallPattern p) {
    for (final s in slotsOf(player)) {
      pattern(s, p);
    }
  }

  void patternTurn(BallPattern p) {
    for (final s in turn.slotPlayer.keys) {
      pattern(s, p);
    }
  }
}

/// ① 흔들기 챌린지: 제한 시간 안에 목표 횟수만큼 흔들기.
///
/// 점수: 혼자면 성공한 차례 수, 번갈아(여럿)면 흔든 횟수 합(기록 비교),
/// 공 2개 동시면 먼저 목표에 닿은 차례 수.
class ShakeCountEngine extends GameEngine with _TurnHelpers {
  ShakeCountEngine(super.rule, super.out, {super.random});

  late final int timeS = rule.intParam('time_s');
  late final int target = rule.intParam('target_count');
  final counts = <int, int>{};

  /// 사람별로 한 차례에 가장 많이 흔든 횟수 (기록용).
  final bestCounts = <int, int>{};

  bool get _endEarly => names.length == 1 || simultaneous;

  @override
  String get readyDetail => '$timeS초 안에 $target번 흔들어!';

  @override
  void beginTurn() {
    phase = 'play';
    counts
      ..clear()
      ..addEntries(turn.players.map((p) => MapEntry(p, 0)));
    deadline = now + Duration(seconds: timeS);
    headline = '흔들어!';
    detail = _countText();
    setActions(const []);
    patternTurn(BallPattern.go);
  }

  String _countText() =>
      turn.players.map((p) => '${names[p]} ${counts[p]}번').join(' · ');

  @override
  void handleEvent(String slot, BallEvent e) {
    if (phase != 'play' || e is! ShakeEvent) return;
    final p = playerOf(slot);
    if (p == null) return;
    counts[p] = counts[p]! + 1;
    pattern(slot, rule.feedback.onEvent);
    detail = _countText();
    if (_endEarly && counts[p]! >= target) _end(firstTo: p);
  }

  @override
  void handleTick() {
    final d = deadline;
    if (phase == 'play' && d != null && now >= d) _end();
  }

  void _end({int? firstTo}) {
    final last = lastTurn;
    for (final c in counts.entries) {
      if (c.value > (bestCounts[c.key] ?? 0)) bestCounts[c.key] = c.value;
    }
    if (simultaneous) {
      if (firstTo != null) scores[firstTo] += 1;
      log('차례 끝: ${_countText()}${firstTo != null ? ' → ${names[firstTo]} 먼저!' : ''}');
      if (!last) {
        for (final p in turn.players) {
          patternPlayer(
              p, p == firstTo ? rule.feedback.onWin : rule.feedback.onLose);
        }
      }
    } else if (names.length == 1) {
      final ok = counts[0]! >= target;
      if (ok) scores[0] += 1;
      log('차례 끝: ${counts[0]}번 ${ok ? '성공' : '실패'}');
      if (!last) {
        patternTurn(ok ? rule.feedback.onWin : rule.feedback.onLose);
        out.say(ok ? '성공!' : '아깝다!');
      }
    } else {
      final p = turn.players.first;
      scores[p] += counts[p]!;
      log('차례 끝: ${names[p]} ${counts[p]}번');
      if (!last) out.say('${names[p]} ${counts[p]}번!');
    }
    endTurn();
  }
}

/// ② 폭탄 돌리기: 비공개 타이머가 다 되면 펑. 누가 들고 있었는지는 사람이 고른다.
///
/// 점수: 살아남은 라운드 수.
class BombPassEngine extends GameEngine with _TurnHelpers {
  BombPassEngine(super.rule, super.out, {super.random});

  late final int fuseMin = rule.intParam('fuse_min_s');
  late final int fuseMax = rule.intParam('fuse_max_s');
  late final bool speedup = rule.boolParam('tick_speedup');
  late final List<int> booms = List.filled(names.length, 0);

  /// 이만큼 움직임이 없으면 "오래 들고 있음" → 째깍이 두 배 빨라짐.
  static const holdTooLong = Duration(seconds: 4);

  Duration _start = Duration.zero;
  Duration fuse = Duration.zero;
  Duration _lastMove = Duration.zero;
  Duration _nextTick = Duration.zero;

  @override
  List<Turn> buildTurns() => [
        for (var r = 0; r < rule.rounds; r++)
          Turn(r, [for (var p = 0; p < names.length; p++) p],
              {for (final s in slots) s: 0}),
      ];

  @override
  String get readyDetail => '둥글게 서서 공을 들어! 시작하면 빨리 넘겨!';

  @override
  void beginTurn() {
    phase = 'play';
    final spanMs = (fuseMax - fuseMin) * 1000;
    fuse = Duration(milliseconds: fuseMin * 1000 + random.nextInt(spanMs + 1));
    _start = now;
    _lastMove = now;
    _nextTick = now;
    headline = '째깍째깍… 빨리 넘겨!';
    detail = '폭탄이 언제 터질지 몰라!';
    setActions(const []);
  }

  /// 다음 째깍까지 간격(ms).
  int tickIntervalMs() {
    var ms = 1500.0;
    if (speedup) {
      final frac =
          ((now - _start).inMilliseconds / fuse.inMilliseconds).clamp(0.0, 1.0);
      ms -= 1100 * frac;
    }
    if (now - _lastMove > holdTooLong) ms /= 2;
    return max(300, ms.round());
  }

  @override
  void handleEvent(String slot, BallEvent e) {
    if (phase != 'play') return;
    if (e is MoveEvent ||
        e is ThrowEvent ||
        e is ShakeEvent ||
        e is ImpactEvent) {
      _lastMove = now;
    }
  }

  @override
  void handleTick() {
    if (phase != 'play') return;
    if (now - _start >= fuse) {
      phase = 'pick';
      patternAll(rule.feedback.onLose);
      out.say(rule.texts.lose);
      headline = '펑! 누가 들고 있었어?';
      detail = '터질 때 공을 들고 있던 친구를 눌러 줘';
      setActions([
        for (var p = 0; p < names.length; p++) UiAction('pick:$p', names[p]),
      ]);
      log('폭발 (${(fuse.inMilliseconds / 1000).toStringAsFixed(1)}초)');
    } else if (now >= _nextTick) {
      patternAll(rule.feedback.onEvent);
      _nextTick = now.plusMs(tickIntervalMs());
    }
  }

  @override
  void handleAction(String id) {
    if (phase != 'pick' || !id.startsWith('pick:')) return;
    final p = int.tryParse(id.substring(5));
    if (p == null || p < 0 || p >= names.length) return;
    booms[p]++;
    log('${names[p]}이(가) 들고 있었음');
    endTurn();
  }

  @override
  void finish() {
    for (var i = 0; i < names.length; i++) {
      scores[i] = rule.rounds - booms[i];
    }
    super.finish();
  }
}

/// ③ 얼음 땡: 음악 시간 뒤 "멈춰!" → 버티는 동안 SBR가 오면 탈락.
///
/// 공은 허용 흔들림 값을 모르므로(명세에 명령 없음) tolerance는 앱에서
/// "멈춰! 직후 봐주는 시간"으로 쓴다: EASY 1.5초, NORMAL 0.8초, HARD 0.3초.
/// 점수: 끝까지 버틴 차례 수.
class FreezeEngine extends GameEngine with _TurnHelpers {
  FreezeEngine(super.rule, super.out, {super.random});

  late final int playS = rule.intParam('play_s');
  late final int holdS = rule.intParam('hold_s');
  late final int stepS = rule.intParam('hold_step_s');
  late final int graceMs = switch (rule.strParam('tolerance')) {
    'EASY' => 1500,
    'HARD' => 300,
    _ => 800,
  };
  final outPlayers = <int>{};
  Duration _holdStart = Duration.zero;

  /// 사람별 가장 오래 버틴 시간(ms, 기록용).
  final bestHoldMs = <int, int>{};

  void _held(int p, int ms) {
    if (ms > (bestHoldMs[p] ?? 0)) bestHoldMs[p] = ms;
  }

  int holdSecondsFor(int round) => holdS + stepS * round;

  @override
  String get readyDetail =>
      '음악이 나오면 신나게! "멈춰!" 하면 ${holdSecondsFor(turn.round)}초 동안 꼼짝 마!';

  @override
  void beginTurn() {
    phase = 'music';
    outPlayers.clear();
    deadline = now + Duration(seconds: playS);
    headline = '음악 시작! 신나게 움직여!';
    detail = '';
    setActions(const []);
    out.say('음악 시작!');
    patternTurn(rule.feedback.onEvent);
  }

  @override
  void handleTick() {
    final d = deadline;
    if (d == null || now < d) return;
    if (phase == 'music') {
      _freeze();
    } else if (phase == 'hold') {
      _endHold();
    }
  }

  void _freeze() {
    phase = 'hold';
    _holdStart = now;
    deadline = now + Duration(seconds: holdSecondsFor(turn.round));
    headline = '멈춰! 꼼짝 마!';
    out.say('멈춰!');
    for (final s in turn.slotPlayer.keys) {
      out.send(s, const PatCommand(BallPattern.go)); // 흰색 반짝, 진동 없음
      out.send(s, const ArmCommand(EventType.sbr));
    }
  }

  @override
  void handleEvent(String slot, BallEvent e) {
    if (phase != 'hold' || e is! StillBreakEvent) return;
    final p = playerOf(slot);
    if (p == null || outPlayers.contains(p)) return;
    if ((now - _holdStart).inMilliseconds < graceMs) {
      log('${names[p]} 흔들림 봐줌 (멈춘 직후)');
      out.send(slot, const ArmCommand(EventType.sbr));
      return;
    }
    outPlayers.add(p);
    _held(p, (now - _holdStart).inMilliseconds);
    log('${names[p]} 움직임 (${e.heldMs}ms 버팀)');
    pattern(slot, rule.feedback.onLose);
    out.say(names.length == 1 ? rule.texts.lose : '${names[p]} 움직였어!');
    detail = '${outPlayers.map((o) => names[o]).join(', ')} 탈락';
    if (turn.players.every(outPlayers.contains)) _endHold();
  }

  void _endHold() {
    for (final p in turn.players) {
      if (outPlayers.contains(p)) continue;
      _held(p, holdSecondsFor(turn.round) * 1000);
      scores[p] += 1;
      log('${names[p]} 버팀 성공');
      if (!lastTurn) patternPlayer(p, rule.feedback.onWin);
    }
    endTurn();
  }
}

/// ④ 팽이 왕: ARM,SPN 뒤 SPN 이벤트의 최고 rpm 또는 바퀴 수. 점수: 가장 좋은 기록.
class SpinTopEngine extends GameEngine with _TurnHelpers {
  SpinTopEngine(super.rule, super.out, {super.random});

  late final bool byRpm = rule.strParam('measure') == 'MAX_RPM';
  late final int attempts = rule.intParam('attempts');
  static const spinTimeout = Duration(seconds: 20);
  final done = <int>{};

  String get unit => byRpm ? 'rpm' : '바퀴';

  @override
  List<Turn> buildTurns() => [
        for (var r = 0; r < rule.rounds; r++)
          if (simultaneous)
            for (var a = 0; a < attempts; a++)
              Turn(r, [for (var p = 0; p < names.length; p++) p],
                  {for (var p = 0; p < names.length; p++) slots[p]: p},
                  attempt: a)
          else
            for (var p = 0; p < names.length; p++)
              for (var a = 0; a < attempts; a++)
                Turn(r, [p], {for (final s in slots) s: p}, attempt: a),
      ];

  @override
  String get readyDetail => '공을 팽이처럼 돌려! ${byRpm ? '가장 빠르게' : '많이'} 돌수록 좋아 '
      '(${turn.attempt + 1}/$attempts번째)';

  @override
  void beginTurn() {
    phase = 'spin';
    done.clear();
    deadline = now + spinTimeout;
    headline = '돌려!';
    detail = '';
    setActions(const [UiAction('skip', '못 돌렸어요')]);
    for (final s in turn.slotPlayer.keys) {
      out.send(s, const ArmCommand(EventType.spn));
    }
  }

  @override
  void handleEvent(String slot, BallEvent e) {
    if (phase != 'spin' || e is! SpinEvent) return;
    final p = playerOf(slot);
    if (p == null || done.contains(p)) return;
    final v = byRpm ? e.maxRpm : e.turns;
    done.add(p);
    if (v > scores[p]) scores[p] = v;
    log('${names[p]} $v$unit');
    pattern(slot, rule.feedback.onEvent);
    out.say('$v$unit!');
    detail = '${names[p]} $v$unit';
    if (done.length == turn.players.length) endTurn();
  }

  @override
  void handleTick() {
    final d = deadline;
    if (phase == 'spin' && d != null && now >= d) {
      log('시간 초과');
      endTurn();
    }
  }

  @override
  void handleAction(String id) {
    if (phase == 'spin' && id == 'skip') endTurn();
  }

  /// 혼자면 한 번이라도 제대로 돌리면 성공.
  @override
  num get singleWinTarget => 1;
}

/// ⑤ 살금살금 배달: 공은 1.5g 이상 충격마다 IMP를 보내고, 앱이 g 값으로 거른다
/// (EASY ≥3.0g, NORMAL ≥2.0g, HARD ≥1.5g이면 깨짐). MOV→STP 한 번이 배달 한 구간.
///
/// 공 1개(번갈아)는 다 같이 한 팀 이어달리기, 공 2개(동시)는 먼저 다 배달한 쪽이 이김.
/// 센서가 놓칠 때를 위해 "배달 완료" 버튼으로도 구간을 셀 수 있다.
class EggDeliveryEngine extends GameEngine with _TurnHelpers {
  EggDeliveryEngine(super.rule, super.out, {super.random});

  late final double thresholdG = switch (rule.strParam('impact_level')) {
    'EASY' => 3.0,
    'HARD' => 1.5,
    _ => 2.0,
  };
  late final int limitS = rule.intParam('time_limit_s');
  late final int legs = rule.intParam('legs');

  final legsDone = <int, int>{};
  final moving = <int, bool>{};

  /// 'go' | 'broken' | 'done'
  final status = <int, String>{};

  Duration _turnStart = Duration.zero;

  /// 사람(팀)별 가장 빨리 다 배달한 시간(ms, 기록용).
  final bestDeliveryMs = <int, int>{};

  @override
  bool get isTeam => !simultaneous;

  @override
  List<String> buildNames() => simultaneous ? super.buildNames() : ['우리 팀'];

  @override
  String get readyDetail => '공은 달걀이야! $limitS초 안에 $legs번 살살 배달해!';

  @override
  void beginTurn() {
    phase = 'carry';
    _turnStart = now;
    for (final p in turn.players) {
      legsDone[p] = 0;
      moving[p] = false;
      status[p] = 'go';
    }
    deadline = now + Duration(seconds: limitS);
    headline = '살금살금 출발!';
    detail = _progress();
    setActions([
      for (final p in turn.players)
        UiAction('leg:$p', isTeam ? '배달 완료!' : '${names[p]} 배달 완료'),
    ]);
    patternTurn(BallPattern.go);
  }

  String _progress() => turn.players.map((p) {
        final s = status[p];
        final state = s == 'broken'
            ? '깨짐'
            : s == 'done'
                ? '성공'
                : '${legsDone[p]}/$legs';
        return isTeam ? '배달 $state' : '${names[p]} $state';
      }).join(' · ');

  @override
  void handleEvent(String slot, BallEvent e) {
    if (phase != 'carry') return;
    final p = playerOf(slot);
    if (p == null || status[p] != 'go') return;
    switch (e) {
      case ImpactEvent(:final g) when g >= thresholdG:
        status[p] = 'broken';
        log('${names[p]} 깨짐 (${g}g)');
        pattern(slot, rule.feedback.onLose);
        out.say(rule.texts.lose);
        detail = _progress();
        if (turn.players.every((q) => status[q] != 'go')) endTurn();
      case MoveEvent():
        moving[p] = true;
      case StopEvent():
        if (moving[p] == true) {
          moving[p] = false;
          _leg(p);
        }
      default:
        break;
    }
  }

  @override
  void handleAction(String id) {
    if (phase != 'carry' || !id.startsWith('leg:')) return;
    final p = int.tryParse(id.substring(4));
    if (p == null || status[p] != 'go') return;
    moving[p] = false;
    _leg(p);
  }

  void _leg(int p) {
    legsDone[p] = legsDone[p]! + 1;
    log('${names[p]} 배달 ${legsDone[p]}/$legs');
    if (legsDone[p]! < legs) {
      for (final s in slotsOf(p)) {
        pattern(s, rule.feedback.onEvent);
      }
      detail = _progress();
      return;
    }
    status[p] = 'done';
    final took = (now - _turnStart).inMilliseconds;
    if (took < (bestDeliveryMs[p] ?? took + 1)) bestDeliveryMs[p] = took;
    scores[p] += 1;
    if (!lastTurn) patternPlayer(p, rule.feedback.onWin);
    out.say(isTeam ? '배달 성공!' : '${names[p]} 배달 성공!');
    endTurn(); // 팀이면 끝, 동시면 먼저 끝낸 쪽이 이 차례를 이김
  }

  @override
  void handleTick() {
    final d = deadline;
    if (phase == 'carry' && d != null && now >= d) {
      log('시간 끝');
      out.say('시간 끝!');
      endTurn();
    }
  }
}
