// 비전 라운드 (명세 §3-4). 순수 Dart.
//
// READY → (MOV) MOVING → (STP) STOPPED → PAT,CAPTURE + "사진 찍어 줘"
//   → 사진 → /vision/judge → SCORED 또는 RETAKE
// 촬영이 끝날 때까지(MOVING·STOPPED·JUDGING) 진동 패턴은 보내지 않는다.

import '../protocol/messages.dart';
import 'engine.dart';
import 'vision_scoring.dart';

/// 사진 판정기. 앱에서는 HTTP 서버, 테스트에서는 가짜.
abstract class VisionJudge {
  Future<JudgeResult> judge(List<int> jpeg,
      {required String mat, required String ball});
}

class VisionGameEngine extends GameEngine {
  VisionGameEngine(super.rule, super.out, this.judge, {super.random}) {
    rules = visionRulesFor(rule, rule.players.count, random);
  }

  final VisionJudge judge;
  late final VisionRules rules;
  final records = <ThrowRecord>[];
  ThrowPlan? current;
  bool _thrown = false;

  /// SCORED에서 "다시 찍기"를 눌렀으면 다음 결과가 마지막 기록을 바꾼다.
  bool _replacing = false;

  /// 공 1개 (VISION은 balls = 1).
  String get slot => slots.first;

  static const _noVibration = {'moving', 'stopped', 'judging'};

  @override
  bool allowPattern(BallPattern p) =>
      !(p.vibrates && _noVibration.contains(phase));

  @override
  List<Turn> buildTurns() => [Turn(0, const [0], {slot: 0})];

  @override
  num get singleWinTarget => rules.singleWinTarget;

  @override
  void start(Duration now) {
    this.now = now;
    out.send(slot, const ModeCommand(BallMode.game));
    _nextThrow();
    notify();
  }

  @override
  void beginTurn() {} // 비전은 'start' 버튼 없이 공이 움직이면 시작

  void _nextThrow() {
    _replacing = false;
    final plan = rules.next(records);
    if (plan == null) {
      _updateScores();
      finish();
      return;
    }
    current = plan;
    _thrown = false;
    phase = 'ready';
    final multiRound = rule.rounds > 1;
    headline = [
      if (multiRound) '${plan.round + 1}${rule.type.code == 'BINGO' ? '판' : '라운드'}',
      if (names.length > 1) '${names[plan.player]} 차례!' else '굴려 봐!',
    ].join(' · ');
    final p = rules.prompt(plan);
    detail = p.isEmpty ? rule.texts.intro : p;
    if (p.isNotEmpty) out.say(p);
    setActions(const [UiAction('stopped', '멈췄어요')]);
    pattern(slot, rule.feedback.onEvent); // 공이 아직 손에 있을 때만 진동
  }

  @override
  void handleEvent(String slot, BallEvent e) {
    if (slot != this.slot) return;
    switch (e) {
      case ThrowEvent() when phase == 'ready' || phase == 'moving':
        _thrown = true;
      case MoveEvent() when phase == 'ready' || phase == 'stopped':
        // 멈춘 뒤 사진 전에 다시 움직이면 다시 기다린다
        phase = 'moving';
        headline = '굴러간다!';
        setActions(const [UiAction('stopped', '멈췄어요')]);
      case StopEvent() when phase == 'ready' || phase == 'moving':
        _stopped();
      default:
        break;
    }
  }

  void _stopped() {
    phase = 'stopped';
    _sendCapture();
    headline = '멈췄다! 사진 찍어 줘';
    detail = '매트 네 모서리가 다 보이게 위에서 찍어 줘';
    out.say('사진 찍어 줘!');
    setActions(const [
      UiAction('photo', '사진 찍기'),
      UiAction('manual', '직접 고르기'),
    ]);
  }

  void _sendCapture() => out.send(slot, const PatCommand(BallPattern.capture));

  @override
  void handleAction(String id) {
    switch (id) {
      case 'stopped' when phase == 'ready' || phase == 'moving':
        _stopped();
      case 'manual' when phase == 'stopped' || phase == 'retake':
        phase = 'pick';
        headline = '공이 어디에 멈췄어?';
        setActions([
          for (final (z, label) in rules.manualZones) UiAction('zone:$z', label),
          const UiAction('back', '사진 찍기로'),
        ]);
      case 'back' when phase == 'pick':
        _stopped();
      case 'retake' when phase == 'scored':
        _replacing = true;
        _stopped();
      case 'next' when phase == 'scored':
        _nextThrow();
      default:
        if (id.startsWith('zone:') && phase == 'pick') {
          _score(Landing(zone: id.substring(5), thrown: _thrown), manual: true);
        }
    }
  }

  /// 찍은 사진을 판정 서버로 보낸다. STOPPED 또는 RETAKE에서만.
  Future<void> submitPhoto(List<int> jpeg) async {
    if (phase != 'stopped' && phase != 'retake') return;
    phase = 'judging';
    headline = '판정 중…';
    setActions(const []);
    notify();
    JudgeResult r;
    try {
      r = await judge.judge(jpeg, mat: rules.mat, ball: slot);
    } catch (e) {
      r = JudgeResult.networkError('서버에 연결할 수 없어요. 직접 골라 줘');
    }
    if (finished) return;
    applyJudge(r);
    notify();
  }

  /// 판정 결과 반영 (테스트에서 바로 부를 수 있게 공개).
  void applyJudge(JudgeResult r) {
    if (r.ok) {
      _score(Landing(zone: r.zone, x: r.x, y: r.y, thrown: _thrown));
      return;
    }
    phase = 'retake';
    headline = '다시 찍어 줘';
    detail = r.hintText;
    log('다시 찍기: ${r.retake}');
    out.say(r.hintText);
    _sendCapture();
    setActions(const [
      UiAction('photo', '다시 찍기'),
      UiAction('manual', '직접 고르기'),
    ]);
  }

  void _score(Landing l, {bool manual = false}) {
    final plan = current!;
    final replace = _replacing && records.isNotEmpty;
    final before = replace ? records.sublist(0, records.length - 1) : records;
    final outcome = rules.evaluate(plan, l, before);
    final rec = ThrowRecord(plan, l, outcome, manual: manual);
    final who = names.length > 1 ? '${names[plan.player]}: ' : '';
    if (replace) {
      log('$who다시 찍음: "${records.last.outcome.text}" → "${outcome.text}"');
      records[records.length - 1] = rec;
    } else {
      log('$who${outcome.text}${manual ? ' (직접 고름)' : ''}');
      records.add(rec);
    }
    _replacing = false;
    _updateScores();
    phase = 'scored'; // 여기부터 진동 가능
    headline = outcome.text;
    detail = '';
    out.say(outcome.text);
    pattern(slot, outcome.success ? rule.feedback.onWin : rule.feedback.onLose);
    setActions(const [UiAction('next', '다음'), UiAction('retake', '다시 찍기')]);
  }

  void _updateScores() {
    final t = rules.totals(records);
    for (var i = 0; i < scores.length; i++) {
      scores[i] = t[i];
    }
  }
}
