// 게임 엔진 공통 부분. 순수 Dart (Flutter 없음) — 테스트에서 가짜 이벤트로 돌린다.
//
// 화면은 엔진의 [GameEngine.headline], [GameEngine.remaining], [GameEngine.scores],
// [GameEngine.actions]만 보고 그린다. 버튼을 누르면 [GameEngine.act],
// 공 이벤트는 [GameEngine.onEvent], 시계는 [GameEngine.tick]으로 넣는다.

import 'dart:async';
import 'dart:math';

import '../protocol/messages.dart';
import 'rule.dart';

/// 엔진이 바깥으로 내보내는 것: 공 명령과 읽어 줄 말.
abstract class GameOutput {
  void send(String slot, BallCommand cmd);
  void say(String text);
}

/// 화면에 보일 버튼.
class UiAction {
  const UiAction(this.id, this.label);
  final String id;
  final String label;
  @override
  String toString() => '$id:$label';
}

/// 한 차례. [players]가 이번에 하는 사람(번호 0부터), [slotPlayer]는 공 자리 → 사람.
class Turn {
  Turn(this.round, this.players, this.slotPlayer, {this.attempt = 0});
  final int round;
  final List<int> players;
  final Map<String, int> slotPlayer;
  final int attempt;
}

class GameResult {
  GameResult({
    required this.names,
    required this.scores,
    required this.winners,
    required this.won,
    required this.message,
  });
  final List<String> names;
  final List<num> scores;

  /// 이긴 사람 번호들 (비기면 여럿, 아무도 없으면 빈 목록).
  final List<int> winners;

  /// 혼자/팀 게임이면 성공 여부, 여럿이면 승자가 있는지.
  final bool won;
  final String message;
}

abstract class GameEngine {
  GameEngine(this.rule, this.out, {Random? random})
      : random = random ?? Random();

  final Rule rule;
  final GameOutput out;
  final Random random;

  late final List<String> names = buildNames();
  late final List<num> scores = List<num>.filled(names.length, 0);
  late final List<Turn> turns = buildTurns();
  int turnIndex = 0;
  Turn get turn => turns[turnIndex];

  /// 지금 단계 (엔진마다 다름, 'ready'는 공통: 차례 시작 전).
  String phase = 'intro';
  String headline = '';
  String detail = '';
  Duration now = Duration.zero;
  Duration? deadline;
  List<UiAction> actions = const [];
  final history = <String>[];
  GameResult? result;
  bool get finished => result != null;

  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;

  Duration? get remaining {
    final d = deadline;
    if (d == null) return null;
    final r = d - now;
    return r.isNegative ? Duration.zero : r;
  }

  /// 이번 규칙이 쓰는 공 자리.
  List<String> get slots => const ['A', 'B'].take(rule.players.balls).toList();

  /// 공 2개 동시 게임에서 실제로 하는 사람 수.
  int get simultaneousCount => min(rule.players.count, rule.players.balls);

  bool get simultaneous => rule.players.turns == Turns.simultaneous;

  /// 고른 닉네임 (시작 전에 넣는다). 모자라는 자리는 "N번".
  List<String>? playerNames;

  List<String> buildNames() {
    final n = simultaneous ? simultaneousCount : rule.players.count;
    final given = playerNames ?? const <String>[];
    return [
      for (var i = 0; i < n; i++) i < given.length ? given[i] : '${i + 1}번'
    ];
  }

  /// 기본: 동시면 라운드마다 다 같이, 번갈아면 라운드마다 한 명씩.
  List<Turn> buildTurns() => [
        for (var r = 0; r < rule.rounds; r++)
          if (simultaneous)
            Turn(r, [for (var p = 0; p < names.length; p++) p],
                {for (var p = 0; p < names.length; p++) slots[p]: p})
          else
            for (var p = 0; p < names.length; p++)
              Turn(r, [p], {for (final s in slots) s: p}),
      ];

  String get whoseTurn =>
      turn.players.length == names.length && names.length > 1
          ? '모두'
          : turn.players.map((p) => names[p]).join(', ');

  /// 'ready' 단계에서 보여 줄 설명.
  String get readyDetail => rule.texts.intro;

  // ---- 바깥에서 부르는 것 ----

  void start(Duration now) {
    this.now = now;
    for (final s in slots) {
      out.send(s, const ModeCommand(BallMode.game));
    }
    _ready();
    notify();
  }

  void onEvent(String slot, BallEvent e, Duration now) {
    this.now = now;
    if (finished) return;
    handleEvent(slot, e);
    notify();
  }

  void tick(Duration now) {
    this.now = now;
    if (finished || phase == 'intro') return;
    handleTick();
    notify();
  }

  void act(String id, Duration now) {
    this.now = now;
    if (finished) return;
    if (id == 'start' && phase == 'ready') {
      log('${rule.rounds > 1 ? '${turn.round + 1}라운드 ' : ''}$whoseTurn 시작');
      beginTurn();
    } else {
      handleAction(id);
    }
    notify();
  }

  void dispose() => _changes.close();

  // ---- 하위 클래스가 채우는 것 ----

  void beginTurn();
  void handleEvent(String slot, BallEvent e);
  void handleTick() {}
  void handleAction(String id) {}

  /// 혼자일 때 이기려면 필요한 점수 (기본: 차례의 절반 이상 성공).
  num get singleWinTarget => (turns.length / 2).ceil();

  /// 팀 게임(모두가 한 편)이면 true.
  bool get isTeam => false;

  // ---- 도우미 ----

  void notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  void log(String s) => history.add(s);

  void setActions(List<UiAction> a) => actions = a;

  /// 피드백 패턴 보내기. 하위 클래스가 [allowPattern]으로 막을 수 있다.
  void pattern(String slot, BallPattern p) {
    if (!allowPattern(p)) return;
    out.send(slot, PatCommand(p));
  }

  void patternAll(BallPattern p) {
    for (final s in slots) {
      pattern(s, p);
    }
  }

  bool allowPattern(BallPattern p) => true;

  /// 이 공 자리가 이번 차례에 누구인지 (없으면 null).
  int? playerOf(String slot) => turn.slotPlayer[slot];

  void _ready() {
    phase = 'ready';
    deadline = null;
    final multiRound = rule.rounds > 1;
    headline = names.length > 1 || multiRound
        ? '${multiRound ? '${turn.round + 1}라운드 · ' : ''}$whoseTurn 차례!'
        : '준비됐나요?';
    detail = readyDetail;
    setActions(const [UiAction('start', '시작!')]);
    final rs = rule.texts.roundStart;
    final firstOfRound =
        turnIndex == 0 || turns[turnIndex - 1].round != turn.round;
    if (rs != null && firstOfRound) out.say(rs);
  }

  void endTurn() {
    turnIndex++;
    if (turnIndex >= turns.length) {
      finish();
    } else {
      _ready();
    }
  }

  void finish() {
    phase = 'done';
    deadline = null;
    setActions(const []);
    final List<int> winners;
    final bool won;
    if (names.length == 1 || isTeam) {
      won = scores.first >= singleWinTarget;
      winners = won ? [0] : [];
    } else {
      final best = scores.reduce(max);
      winners = best > 0
          ? [
              for (var i = 0; i < scores.length; i++)
                if (scores[i] == best) i
            ]
          : <int>[];
      won = winners.isNotEmpty;
    }
    final String message;
    if (names.length == 1 || isTeam) {
      message = won ? rule.texts.win : rule.texts.lose;
    } else if (winners.isEmpty) {
      message = rule.texts.lose;
    } else if (winners.length > 1) {
      message =
          '비겼어요! ${winners.map((w) => names[w]).join(', ')} 모두 ${rule.texts.win}';
    } else {
      message = '${names[winners.first]} 승리! ${rule.texts.win}';
    }
    patternAll(won ? rule.feedback.onWin : rule.feedback.onLose);
    headline = message;
    detail = '';
    out.say(message);
    log('끝: $message');
    result = GameResult(
        names: names,
        scores: List.of(scores),
        winners: winners,
        won: won,
        message: message);
  }
}
