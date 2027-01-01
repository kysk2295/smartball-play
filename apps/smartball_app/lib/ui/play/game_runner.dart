import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../ball/ball_link.dart';
import '../../ball/ball_sfx.dart';
import '../../game/engine.dart';
import '../../game/engine_factory.dart';
import '../../game/rule.dart';
import '../../game/sensor_games.dart';
import '../../game/vision_game.dart';
import '../../game/vision_scoring.dart';
import '../../protocol/messages.dart';
import '../../services/app_state.dart';

/// 엔진의 공 자리(A/B)를 실제 연결된 공에 잇고, 말은 TTS로.
class LinkOutput implements GameOutput {
  LinkOutput(this.links, {this.onSend, this.sound});
  final Map<String, BallLink> links;
  final void Function(String slot, BallCommand cmd)? onSend;

  /// 이 신호와 함께 낼 효과음 (없으면 null).
  final Sfx? Function(BallPattern p)? sound;

  @override
  void send(String slot, BallCommand cmd) {
    if (app.demo) return;
    links[slot]?.send(cmd);
    onSend?.call(slot, cmd);
    final l = links[slot];
    if (l == null || cmd is! PatCommand) return;
    final s = sound?.call(cmd.pattern);
    if (s != null) unawaited(app.speech.effect(l, s));
  }

  @override
  void say(String text) {
    if (app.demo) return;
    unawaited(app.speech.say(text));
  }
}

/// 판정 요청의 `ball`은 실제 공 이름(A/B) — 공마다 CAPTURE 색이 다르다.
class LinkJudge implements VisionJudge {
  LinkJudge(this.links);
  final Map<String, BallLink> links;

  @override
  Future<JudgeResult> judge(List<int> jpeg,
          {required String mat, required String ball}) =>
      app.api.judge(jpeg, mat: mat, ball: links[ball]?.slot ?? ball);
}

/// 규칙이 쓰는 공 자리 → 연결된 공. 모자라면 null.
Map<String, BallLink>? mapLinks(Rule rule) {
  final connected = app.balls.connected;
  if (rule.players.balls == 1) {
    return connected.isEmpty ? null : {'A': connected.first};
  }
  final a = app.balls.link('A'), b = app.balls.link('B');
  if (a == null ||
      b == null ||
      !connected.contains(a) ||
      !connected.contains(b)) {
    return null;
  }
  return {'A': a, 'B': b};
}

/// 게임 한 판: 엔진 + 시계 + 공 이벤트.
class GameRunner extends ChangeNotifier {
  GameRunner(this.rule,
      {Map<String, BallLink>? links,
      void Function(String, BallCommand)? onSend})
      // 끊긴 공을 바꿔 끼울 수 있게 고칠 수 있는 지도로
      : links = {...?(links ?? mapLinks(rule))} {
    engine = createEngine(rule, LinkOutput(this.links, onSend: onSend, sound: _soundFor),
        judge: LinkJudge(this.links));
  }

  final Rule rule;
  final Map<String, BallLink> links;
  late final GameEngine engine;
  final clock = Stopwatch();
  final startedAt = DateTime.now();
  final _subs = <StreamSubscription<dynamic>>[];
  final _eventSubs = <String, StreamSubscription<BallEvent>>{};
  Timer? _timer;
  bool _started = false;

  /// 공이 끊겨서 잠깐 멈춤 (시계도 멈춘다).
  bool get paused => _paused;
  bool _paused = false;

  /// 마지막으로 공이 움직인 때 (상태 줄).
  Duration lastMotion = const Duration(hours: -1);

  /// 지금 차례의 제한 시간 전체 (고리 표시).
  Duration? deadlineTotal;
  Duration? _deadlineSeen;

  bool get moving =>
      clock.elapsed - lastMotion < const Duration(milliseconds: 1500);

  /// 신호마다 어울리는 효과음.
  Sfx? _soundFor(BallPattern p) {
    if (engine is FreezeEngine) {
      if (engine.phase == 'music') return null; // 음악이 나온다
      if (engine.phase == 'hold' && p == BallPattern.go) return Sfx.freeze;
    }
    return switch (p) {
      BallPattern.fail => Sfx.lose,
      BallPattern.boom => Sfx.boom,
      BallPattern.capture => Sfx.shutter,
      _ when engine.phase == 'done' => Sfx.win,
      BallPattern.ok => Sfx.good,
      BallPattern.tick when engine is BombPassEngine => Sfx.tick,
      BallPattern.tick when engine is VisionGameEngine => Sfx.start, // 새 차례
      BallPattern.tick => Sfx.good, // 흔들기 1번, 배달 1번, 팽이 기록
      BallPattern.go => Sfx.start,
    };
  }

  void _effectAll(Sfx s) {
    if (app.demo) return;
    for (final l in links.values) {
      unawaited(app.speech.effect(l, s));
    }
  }

  int _counted = 0;

  /// 끝나기 3, 2, 1초 전. 얼음 땡 음악은 언제 멈출지 몰라야 하니 빼고.
  void _countdown() {
    final left = engine.remaining;
    if (left == null || engine.finished || engine.phase == 'music') return;
    final s = (left.inMilliseconds / 1000).ceil();
    if (s == _counted) return;
    _counted = s;
    if (s >= 1 && s <= 3) _effectAll(Sfx.count);
  }

  bool _music = false;

  /// 얼음 땡의 음악 시간에만 음악.
  void _musicTime() {
    final on = engine is FreezeEngine && engine.phase == 'music' && !_paused;
    if (on == _music || app.demo) return;
    _music = on;
    if (on) {
      unawaited(app.speech
          .music(links.values, engine.remaining ?? const Duration(seconds: 10)));
    } else {
      app.speech.stopMusic();
    }
  }

  void start() {
    _started = true;
    for (final e in links.entries) {
      _listen(e.key, e.value);
    }
    _subs.add(engine.changes.listen((_) => _changed()));
    clock.start();
    engine.start(clock.elapsed);
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_paused) return;
      engine.tick(clock.elapsed);
      _countdown();
      notifyListeners(); // 고리·시간 표시
    });
  }

  void _listen(String key, BallLink l) {
    _eventSubs.remove(key)?.cancel();
    _eventSubs[key] = l.events.listen((ev) {
      if (_paused) return; // 멈춘 동안 흔든 건 안 센다
      if (ev is MoveEvent ||
          ev is ShakeEvent ||
          ev is ThrowEvent ||
          ev is ImpactEvent) {
        lastMotion = clock.elapsed;
      }
      if (ev is ThrowEvent &&
          !app.demo &&
          (engine is VisionGameEngine || engine is BombPassEngine) &&
          !engine.finished) {
        unawaited(app.speech.effect(l, Sfx.whoosh));
      }
      engine.onEvent(key, ev, clock.elapsed);
    });
  }

  /// 잠깐 멈춤: 시계를 세워서 제한 시간도 그대로.
  void pause() {
    if (_paused || engine.finished) return;
    _paused = true;
    clock.stop();
    _musicTime();
    notifyListeners();
  }

  void resume() {
    if (!_paused) return;
    _paused = false;
    if (!engine.finished) clock.start();
    _musicTime();
    notifyListeners();
  }

  /// 끊겼던 자리에 다시 이어진 공(또는 가상 공)을 끼운다.
  void rebind(String key, BallLink l) {
    if (links[key] == l) return;
    links[key] = l;
    if (_started) _listen(key, l);
    notifyListeners();
  }

  void _changed() {
    final d = engine.deadline;
    if (d != _deadlineSeen) {
      _deadlineSeen = d;
      deadlineTotal = d == null ? null : d - engine.now;
    }
    if (engine.finished) {
      _timer?.cancel();
      _timer = null;
    }
    _musicTime();
    notifyListeners();
  }

  void act(String id) => engine.act(id, clock.elapsed);

  @override
  void dispose() {
    _timer?.cancel();
    if (_music) app.speech.stopMusic();
    for (final s in _subs) {
      s.cancel();
    }
    for (final s in _eventSubs.values) {
      s.cancel();
    }
    engine.dispose();
    super.dispose();
  }
}
