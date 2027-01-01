// BLE 메시지 (명세 v1 §1). Flutter 없이 돌아가는 순수 Dart.

/// 공이 보내는 동작 이벤트 이름 (`E,<seq>,<이름>,...`).
enum EventType {
  shk('SHK'),
  mov('MOV'),
  stp('STP'),
  sbr('SBR'),
  spn('SPN'),
  imp('IMP'),
  thr('THR');

  const EventType(this.code);
  final String code;

  static EventType? fromCode(String code) {
    for (final t in values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

/// 공 → 앱 메시지 (이벤트 특성 한 줄).
sealed class BallMessage {
  const BallMessage();
}

/// `E,<seq>,...` 동작 이벤트. 종류별로 하위 클래스가 값을 가진다.
sealed class BallEvent extends BallMessage {
  const BallEvent(this.seq);
  final int seq;
  EventType get type;
}

/// `E,<seq>,SHK,<세기>` 흔들기 1회.
class ShakeEvent extends BallEvent {
  const ShakeEvent(super.seq, this.strength);
  final double strength;
  @override
  EventType get type => EventType.shk;
}

/// `E,<seq>,MOV` 움직이기 시작.
class MoveEvent extends BallEvent {
  const MoveEvent(super.seq);
  @override
  EventType get type => EventType.mov;
}

/// `E,<seq>,STP,<ms>` 멈춤 확정.
class StopEvent extends BallEvent {
  const StopEvent(super.seq, this.quietMs);
  final int quietMs;
  @override
  EventType get type => EventType.stp;
}

/// `E,<seq>,SBR,<ms>` 가만히 버티다 흔들림.
class StillBreakEvent extends BallEvent {
  const StillBreakEvent(super.seq, this.heldMs);
  final int heldMs;
  @override
  EventType get type => EventType.sbr;
}

/// `E,<seq>,SPN,<rpm>,<바퀴>` 돌리기 끝.
class SpinEvent extends BallEvent {
  const SpinEvent(super.seq, this.maxRpm, this.turns);
  final int maxRpm;
  final int turns;
  @override
  EventType get type => EventType.spn;
}

/// `E,<seq>,IMP,<g>` 충격.
class ImpactEvent extends BallEvent {
  const ImpactEvent(super.seq, this.g);
  final double g;
  @override
  EventType get type => EventType.imp;
}

/// `E,<seq>,THR,<ms>` 던짐 후보(자유낙하).
class ThrowEvent extends BallEvent {
  const ThrowEvent(super.seq, this.freefallMs);
  final int freefallMs;
  @override
  EventType get type => EventType.thr;
}

/// 공에 충전 전기가 들어오는지 (`S`의 다섯째 칸, 펌웨어 4.2부터).
enum BallPower {
  /// 들어오는 전기 없음.
  none,

  /// 충전 중.
  charging,

  /// 전기는 들어오지만 충전은 안 함 (다 찼거나 멈춤).
  idle,
}

/// `S,<boot>,<fw>,<batt>[,<power>]` 상태.
class StatusMessage extends BallMessage {
  const StatusMessage(this.boot, this.firmware, this.battery, [this.power]);
  final String boot;
  final String firmware;

  /// 배터리 %, 모르면 null (`-1`).
  final int? battery;

  /// 충전 상태. 예전 펌웨어라 모르면 null.
  final BallPower? power;

  /// 배터리가 적어 공이 빛과 소리를 꺼 둔 상태 (펌웨어 Config.h kBatteryLowPercent).
  bool get saving => battery != null && battery! <= 5;
}

/// `A,<id>,OK|ERR` 명령 응답.
class AckMessage extends BallMessage {
  const AckMessage(this.id, this.ok);
  final int id;
  final bool ok;
}

/// 한 줄을 해석한다. 형식이 틀리면 [FormatException].
BallMessage parseBallMessage(String raw) {
  final line = raw.replaceAll('\u0000', '').trim();
  final f = line.split(',');
  FormatException bad(String why) => FormatException('$why: "$line"');
  int intAt(int i) {
    if (i >= f.length) throw bad('값이 모자람');
    final v = int.tryParse(f[i]);
    if (v == null) throw bad('정수가 아님(${f[i]})');
    return v;
  }

  double numAt(int i) {
    if (i >= f.length) throw bad('값이 모자람');
    final v = double.tryParse(f[i]);
    if (v == null) throw bad('숫자가 아님(${f[i]})');
    return v;
  }

  void needLen(int n) {
    if (f.length != n) throw bad('칸 수가 $n이 아님');
  }

  switch (f.first) {
    case 'E':
      if (f.length < 3) throw bad('이벤트가 짧음');
      final seq = intAt(1);
      if (seq < 0 || seq > 65535) throw bad('seq 범위');
      final type = EventType.fromCode(f[2]);
      switch (type) {
        case EventType.shk:
          needLen(4);
          return ShakeEvent(seq, numAt(3));
        case EventType.mov:
          needLen(3);
          return MoveEvent(seq);
        case EventType.stp:
          needLen(4);
          return StopEvent(seq, intAt(3));
        case EventType.sbr:
          needLen(4);
          return StillBreakEvent(seq, intAt(3));
        case EventType.spn:
          needLen(5);
          return SpinEvent(seq, intAt(3), intAt(4));
        case EventType.imp:
          needLen(4);
          return ImpactEvent(seq, numAt(3));
        case EventType.thr:
          needLen(4);
          return ThrowEvent(seq, intAt(3));
        case null:
          throw bad('모르는 이벤트(${f[2]})');
      }
    case 'S':
      if (f.length != 5) needLen(4); // 4칸은 펌웨어 4.1까지
      final batt = intAt(3);
      final power = f.length == 5 ? intAt(4) : null;
      if (power != null && (power < 0 || power >= BallPower.values.length)) {
        throw bad('충전 상태 범위');
      }
      return StatusMessage(f[1], f[2], batt < 0 ? null : batt,
          power == null ? null : BallPower.values[power]);
    case 'A':
      needLen(3);
      if (f[2] != 'OK' && f[2] != 'ERR') throw bad('응답이 OK/ERR가 아님');
      return AckMessage(intAt(1), f[2] == 'OK');
    default:
      throw bad('모르는 메시지 종류');
  }
}

/// 정해진 패턴 (§1-2 PAT). 규칙 JSON의 feedback 값과 같다.
enum BallPattern {
  ok('OK'),
  fail('FAIL'),
  tick('TICK'),
  boom('BOOM'),
  go('GO'),
  capture('CAPTURE');

  const BallPattern(this.code);
  final String code;

  /// 진동이 들어 있는 패턴 (비전 촬영 중에는 보내지 않는다).
  bool get vibrates => this != go && this != capture;

  static BallPattern? fromCode(String? code) {
    for (final p in values) {
      if (p.code == code) return p;
    }
    return null;
  }
}

/// 앱 → 공 명령 (§1-2). [encode]가 `C,<id>,...` 한 줄을 만든다.
sealed class BallCommand {
  const BallCommand();
  String get body;
  String encode(int id) => 'C,$id,$body';
  bool get vibrates => false;
}

class LedCommand extends BallCommand {
  const LedCommand(this.r, this.g, this.b);
  const LedCommand.off() : this(0, 0, 0);
  final int r, g, b;
  bool get isOff => r <= 0 && g <= 0 && b <= 0;
  @override
  String get body =>
      'LED,${r.clamp(0, 255)},${g.clamp(0, 255)},${b.clamp(0, 255)}';
}

class VibCommand extends BallCommand {
  const VibCommand(this.ms);
  final int ms;
  @override
  String get body => 'VIB,${ms.clamp(0, 2000)}';
  @override
  bool get vibrates => ms > 0;
}

/// 삐 소리 (펌웨어 4.1부터).
class BeepCommand extends BallCommand {
  const BeepCommand(this.hz, this.ms);
  final int hz, ms;
  @override
  String get body => 'BEEP,${hz.clamp(200, 6000)},${ms.clamp(1, 2000)}';
}

class PatCommand extends BallCommand {
  const PatCommand(this.pattern);
  final BallPattern pattern;
  @override
  String get body => 'PAT,${pattern.code}';
  @override
  bool get vibrates => pattern.vibrates;
}

enum BallMode { game, idle }

class ModeCommand extends BallCommand {
  const ModeCommand(this.mode);
  final BallMode mode;
  @override
  String get body => 'MODE,${mode == BallMode.game ? 'GAME' : 'IDLE'}';
}

class ArmCommand extends BallCommand {
  const ArmCommand(this.event);
  final EventType event;
  @override
  String get body => 'ARM,${event.code}';
}
