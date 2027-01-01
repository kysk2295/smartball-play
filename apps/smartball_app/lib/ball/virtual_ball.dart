import 'dart:async';
import 'dart:math';

import 'ball_link.dart';

/// 화면 버튼으로 움직이는 가상 공.
///
/// 버튼을 누르면 실제 공과 똑같은 `E,...` 줄을 만들어 [handleLine]에 넣는다.
/// 받은 명령은 기록하고 `A,<id>,OK`로 답한다. 그래서 게임 쪽은 차이를 모른다.
class VirtualBall extends BallLink {
  VirtualBall({required super.slot, Random? random})
      : _random = random ?? Random(),
        super(name: 'SmartBall-$slot (가상)') {
    _boot = _random.nextInt(0x10000).toRadixString(16).padLeft(4, '0');
    setState(LinkState.connected);
    handleLine('S,$_boot,virtual,-1');
  }

  final Random _random;
  late final String _boot;
  int _seq = 0;
  DateTime _armedAt = DateTime.now();

  /// 마지막 LED 색/패턴 (패널 표시용).
  String lastOutput = '-';

  @override
  bool get isVirtual => true;

  int _nextSeq() => _seq = (_seq + 1) % 65536;

  void _emit(String rest) => handleLine('E,${_nextSeq()},$rest');

  void shake([double strength = 0.8]) =>
      _emit('SHK,${strength.toStringAsFixed(2)}');
  void move() => _emit('MOV');
  void stop([int quietMs = 800]) => _emit('STP,$quietMs');
  void stillBreak() {
    final held = DateTime.now().difference(_armedAt).inMilliseconds;
    _emit('SBR,$held');
  }

  void spin() => _emit('SPN,${120 + _random.nextInt(180)},${3 + _random.nextInt(12)}');
  void impact(double g) => _emit('IMP,${g.toStringAsFixed(1)}');
  void throwBall([int ms = 350]) => _emit('THR,$ms');

  @override
  Future<void> writeLine(String line) async {
    final f = line.split(',');
    if (f.length < 3 || f[0] != 'C') return;
    final id = f[1];
    final known = switch (f[2]) {
      'LED' || 'VIB' || 'PAT' || 'MODE' || 'ARM' => true,
      _ => false,
    };
    if (f[2] == 'ARM') _armedAt = DateTime.now();
    if (f[2] == 'LED' || f[2] == 'PAT') lastOutput = f.skip(2).join(' ');
    // 실제 공처럼 조금 늦게 답한다.
    Timer(const Duration(milliseconds: 30),
        () => handleLine('A,$id,${known ? 'OK' : 'ERR'}'));
  }

  @override
  Future<void> disconnect() async => setState(LinkState.disconnected);
}
