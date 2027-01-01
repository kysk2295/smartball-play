// 공이 끊겼을 때: 같은 공을 다시 이으면 새 연결을 끊지 않고, 저절로 다시 잇는다.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/ball/ball_link.dart';
import 'package:smartball_app/ball/ball_manager.dart';
import 'package:smartball_app/services/app_services.dart';

/// 진짜 기기 하나. 연결 객체가 여러 개여도 기기는 같은 것을 함께 쓴다.
class _Device {
  bool on = false;
  int failures = 0;
}

class _Link extends BallLink {
  _Link(this.device) : super(slot: 'A', name: 'SmartBall-A') {
    device.on = true;
    setState(LinkState.connected);
  }
  final _Device device;

  @override
  bool get isVirtual => false;
  @override
  String? get chipId => 'chip-1';
  @override
  Future<void> writeLine(String line) async {}
  @override
  Future<void> disconnect() async {
    device.on = false;
    setState(LinkState.disconnected);
  }

  @override
  Future<void> release() async => setState(LinkState.disconnected);

  @override
  bool get canReopen => true;
  @override
  Future<BallLink> reopen() async {
    if (device.failures > 0) {
      device.failures--;
      throw StateError('아직 못 찾음');
    }
    return _Link(device);
  }

  /// 공이 멀어지거나 꺼져서 저절로 끊김.
  void drop() {
    device.on = false;
    setState(LinkState.disconnected);
  }
}

void main() {
  late BallManager m;
  late _Device d;
  setUp(() {
    m = BallManager()..rejoinDelay = const Duration(milliseconds: 5);
    d = _Device();
  });
  Future<void> wait([int ms = 60]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  test('같은 공을 다시 이을 때 새 연결을 끊지 않는다', () async {
    await m.put(_Link(d));
    final again = _Link(d);
    await m.put(again);
    expect(d.on, isTrue);
    expect(m.link('A'), same(again));
    expect(m.connected, [again]);
  });

  test('저절로 끊기면 다시 잇는다 (몇 번 실패해도)', () async {
    final first = _Link(d);
    await m.put(first);
    d.failures = 2;
    first.drop();
    await wait();
    expect(d.on, isTrue);
    expect(m.connected.single, isNot(same(first)));
    // 또 끊겨도 또 잇는다
    (m.link('A')! as _Link).drop();
    await wait();
    expect(d.on, isTrue);
    expect(m.connected, hasLength(1));
  });

  test('직접 끊으면 다시 잇지 않는다', () async {
    await m.put(_Link(d));
    await m.remove('A');
    await wait();
    expect(d.on, isFalse);
    expect(m.link('A'), isNull);
  });

  test('다시 잇는 동안 끊기를 누르면 멈춘다', () async {
    final first = _Link(d);
    await m.put(first);
    d.failures = 1000;
    first.drop();
    await wait(20);
    await m.remove('A');
    d.failures = 0;
    await wait();
    expect(d.on, isFalse);
    expect(m.connected, isEmpty);
  });

  test('끊김과 공이 다시 켜진 것을 적어 둔다', () async {
    final notes = <String>[];
    m.onNote = notes.add;
    final first = _Link(d);
    await m.put(first);
    first.handleLine('S,1A2B,0.4.0,-1');
    first.drop();
    await wait();
    m.link('A')!.handleLine('S,3C4D,0.4.0,-1');
    await wait(5);
    expect(notes.any((n) => n.contains('끊김')), isTrue);
    expect(notes.any((n) => n.contains('1A2B') && n.contains('3C4D')), isTrue);
  });

  test('넣기 전에 이미 끊긴 연결도 다시 잇는다', () async {
    final l = _Link(d)..drop();
    await m.put(l);
    await wait();
    expect(d.on, isTrue);
    expect(m.connected, hasLength(1));
  });

  test('다시 잇기가 실패하는 동안에도 연결하는 중으로 보인다', () async {
    final first = _Link(d);
    await m.put(first);
    d.failures = 1000;
    first.drop();
    await wait(30);
    expect(m.link('A')!.state, LinkState.connecting);
    expect(m.rejoining, [first]);
    await m.remove('A');
    expect(m.rejoining, isEmpty);
  });

  test('마지막 공은 앱을 껐다 켜도 기억하고, 직접 끊으면 잊는다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final a = Settings();
    await a.load();
    await a.rememberBall('A', 'chip-1', 'SmartBall-A');
    await a.rememberBall('B', 'chip-2', 'SmartBall-B');
    final b = Settings();
    await b.load();
    expect(b.lastBalls,
        {'A': ('chip-1', 'SmartBall-A'), 'B': ('chip-2', 'SmartBall-B')});
    await b.rememberBall('B', 'chip-1', 'SmartBall-A'); // 자리를 옮긴 공은 한 번만
    expect(b.lastBalls, {'B': ('chip-1', 'SmartBall-A')});
    await b.forgetBall('B');
    final c = Settings();
    await c.load();
    expect(c.lastBalls, isEmpty);
  });

  test('예전 버전에서 이름 붙인 공 하나는 바로 기억한다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(
        {'ball_names_v1': '{"chip-1":"반짝이","slot:A":"콩이"}'});
    final a = Settings();
    await a.load();
    expect(a.lastBalls, {'A': ('chip-1', 'SmartBall-A')});
    await a.forgetBall('A');
    final b = Settings();
    await b.load();
    expect(b.lastBalls, isEmpty); // 직접 끊은 공은 되살리지 않는다
  });
}
