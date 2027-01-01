import 'dart:convert';
import 'dart:io';

import 'package:smartball_app/game/engine.dart';
import 'package:smartball_app/game/rule.dart';
import 'package:smartball_app/protocol/messages.dart';

class FakeOutput implements GameOutput {
  final sent = <(String, String)>[]; // (slot, body)
  final said = <String>[];

  @override
  void send(String slot, BallCommand cmd) => sent.add((slot, cmd.body));

  @override
  void say(String text) => said.add(text);

  List<String> bodies([String? slot]) =>
      [for (final (s, b) in sent) if (slot == null || s == slot) b];

  void clear() {
    sent.clear();
    said.clear();
  }
}

Map<String, dynamic> gameJson(String id) => jsonDecode(
    File('assets/games/$id.json').readAsStringSync()) as Map<String, dynamic>;

/// 기본 게임을 읽고 일부만 바꾼 규칙.
Rule ruleFor(String id,
    {Map<String, dynamic>? params,
    Map<String, dynamic>? players,
    int? rounds}) {
  final j = gameJson(id);
  if (params != null) (j['params'] as Map).addAll(params);
  if (players != null) (j['players'] as Map).addAll(players);
  if (rounds != null) j['rounds'] = rounds;
  return Rule.fromJson(j);
}

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

/// seq를 자동으로 붙이는 이벤트 만들기.
class Ev {
  int _seq = 0;
  int get _n => ++_seq;
  BallEvent shk() => ShakeEvent(_n, 0.8);
  BallEvent mov() => MoveEvent(_n);
  BallEvent stp() => StopEvent(_n, 800);
  BallEvent sbr(int ms) => StillBreakEvent(_n, ms);
  BallEvent spn(int rpm, int turns) => SpinEvent(_n, rpm, turns);
  BallEvent imp(double g) => ImpactEvent(_n, g);
  BallEvent thr() => ThrowEvent(_n, 300);
}
