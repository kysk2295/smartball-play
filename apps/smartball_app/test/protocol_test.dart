import 'package:flutter_test/flutter_test.dart';
import 'package:smartball_app/ball/ball_link.dart';
import 'package:smartball_app/ball/virtual_ball.dart';
import 'package:smartball_app/protocol/command_tracker.dart';
import 'package:smartball_app/protocol/dedupe.dart';
import 'package:smartball_app/protocol/messages.dart';

/// 쓰기만 기록하는 링크 (응답은 테스트가 넣는다).
class _RecordingLink extends BallLink {
  _RecordingLink()
      : super(slot: 'A', name: 'test', ackTimeout: const Duration(milliseconds: 50)) {
    setState(LinkState.connected);
  }
  final written = <String>[];
  @override
  bool get isVirtual => false;
  @override
  Future<void> writeLine(String line) async => written.add(line);
  @override
  Future<void> disconnect() async => setState(LinkState.disconnected);
}

void main() {
  group('parseBallMessage', () {
    test('이벤트 7종', () {
      final shk = parseBallMessage('E,1,SHK,0.75') as ShakeEvent;
      expect((shk.seq, shk.strength, shk.type), (1, 0.75, EventType.shk));
      expect(parseBallMessage('E,2,MOV'), isA<MoveEvent>());
      expect((parseBallMessage('E,3,STP,1200') as StopEvent).quietMs, 1200);
      expect((parseBallMessage('E,4,SBR,3100') as StillBreakEvent).heldMs, 3100);
      final spn = parseBallMessage('E,5,SPN,240,12') as SpinEvent;
      expect((spn.maxRpm, spn.turns), (240, 12));
      expect((parseBallMessage('E,6,IMP,2.5') as ImpactEvent).g, 2.5);
      expect((parseBallMessage('E,65535,THR,420') as ThrowEvent).freefallMs, 420);
    });

    test('상태와 응답', () {
      final st = parseBallMessage('S,1a2b,1.0.0,87') as StatusMessage;
      expect((st.boot, st.firmware, st.battery), ('1a2b', '1.0.0', 87));
      expect((parseBallMessage('S,ffff,1.0,-1') as StatusMessage).battery, isNull);
      final ok = parseBallMessage('A,12,OK') as AckMessage;
      expect((ok.id, ok.ok), (12, true));
      expect((parseBallMessage('A,999,ERR') as AckMessage).ok, isFalse);
    });

    test('줄 끝 공백·널 문자는 무시', () {
      expect(parseBallMessage('E,7,MOV\r\n'), isA<MoveEvent>());
      expect(parseBallMessage('E,8,STP,10\u0000'), isA<StopEvent>());
    });

    test('잘못된 줄은 FormatException', () {
      for (final bad in [
        '',
        'X,1,MOV',
        'E,1,ZZZ',
        'E,abc,MOV',
        'E,70000,MOV',
        'E,1,SHK',
        'E,1,SHK,abc',
        'E,1,MOV,5',
        'E,1,SPN,200',
        'S,1a2b,1.0',
        'A,1,MAYBE',
        'A,x,OK',
      ]) {
        expect(() => parseBallMessage(bad), throwsFormatException, reason: bad);
      }
    });
  });

  group('명령 만들기', () {
    test('모든 명령 형식', () {
      expect(const LedCommand(255, 0, 255).encode(1), 'C,1,LED,255,0,255');
      expect(const LedCommand.off().encode(2), 'C,2,LED,0,0,0');
      expect(const VibCommand(5000).encode(3), 'C,3,VIB,2000'); // 최대 2000ms
      expect(const PatCommand(BallPattern.capture).encode(4), 'C,4,PAT,CAPTURE');
      expect(const ModeCommand(BallMode.game).encode(5), 'C,5,MODE,GAME');
      expect(const ModeCommand(BallMode.idle).encode(6), 'C,6,MODE,IDLE');
      expect(const ArmCommand(EventType.sbr).encode(7), 'C,7,ARM,SBR');
    });

    test('진동이 들어 있는 패턴', () {
      expect(BallPattern.capture.vibrates, isFalse);
      expect(BallPattern.go.vibrates, isFalse);
      expect(BallPattern.tick.vibrates, isTrue);
      expect(BallPattern.boom.vibrates, isTrue);
    });
  });

  group('EventDeduper', () {
    test('같은 boot의 같은 seq는 버림', () {
      final d = EventDeduper()..onBoot('aaaa');
      expect(d.accept(1), isTrue);
      expect(d.accept(2), isTrue);
      expect(d.accept(1), isFalse);
    });

    test('boot가 바뀌면 seq 1부터 다시 받음', () {
      final d = EventDeduper()..onBoot('aaaa');
      expect(d.accept(1), isTrue);
      d.onBoot('aaaa'); // 같은 boot의 30초 상태 메시지
      expect(d.accept(1), isFalse);
      d.onBoot('bbbb');
      expect(d.accept(1), isTrue);
    });

    test('seq 순환(65535 → 0)과 기억 창', () {
      final d = EventDeduper(window: 4)..onBoot('a');
      expect(d.accept(65535), isTrue);
      expect(d.accept(0), isTrue);
      for (var i = 1; i <= 4; i++) {
        d.accept(i);
      }
      expect(d.accept(65535), isTrue); // 창 밖으로 밀려나서 다시 받음
    });
  });

  group('CommandTracker', () {
    test('id는 1~99 순환', () {
      final t = CommandTracker();
      final ids = [for (var i = 0; i < 100; i++) t.nextId()];
      expect(ids.first, 1);
      expect(ids[98], 99);
      expect(ids[99], 1);
      expect(ids.every((id) => id >= 1 && id <= 99), isTrue);
    });

    test('가장 긴 명령도 20바이트 이하', () {
      expect(const LedCommand(255, 255, 255).encode(99), 'C,99,LED,255,255,255');
      expect(const LedCommand(255, 255, 255).encode(99).length, lessThanOrEqualTo(20));
      for (final c in <BallCommand>[
        const PatCommand(BallPattern.capture),
        const ModeCommand(BallMode.game),
        const ArmCommand(EventType.sbr),
        const VibCommand(2000),
      ]) {
        expect(c.encode(99).length, lessThanOrEqualTo(20), reason: c.body);
      }
    });

    test('OK/ERR/시간 초과', () async {
      final t = CommandTracker(timeout: const Duration(milliseconds: 30));
      final a = t.wait(1), b = t.wait(2), c = t.wait(3);
      expect(t.onAck(1, true), isTrue);
      expect(t.onAck(2, false), isTrue);
      expect(t.onAck(42, true), isFalse);
      expect(await a, AckResult.ok);
      expect(await b, AckResult.err);
      expect(await c, AckResult.timeout);
      expect(t.pendingCount, 0);
    });
  });

  group('BallLink', () {
    test('받은 줄 해석·중복 제거·로그', () async {
      final link = _RecordingLink();
      final got = <BallEvent>[];
      final sub = link.events.listen(got.add);
      link.handleLine('S,abcd,1.0,50');
      link.handleLine('E,1,SHK,0.50\nE,2,MOV'); // 두 줄이 붙어 옴
      link.handleLine('E,1,SHK,0.50'); // 재전송
      link.handleLine('garbage');
      await Future<void>.delayed(Duration.zero);
      expect(got.map((e) => e.type), [EventType.shk, EventType.mov]);
      expect(link.status?.boot, 'abcd');
      expect(link.log.where((l) => l.startsWith('(중복)')), hasLength(1));
      expect(link.log.where((l) => l.startsWith('?')), hasLength(1));
      await sub.cancel();
    });

    test('명령 id 증가와 ACK 추적', () async {
      final link = _RecordingLink();
      final f1 = link.send(const PatCommand(BallPattern.ok));
      final f2 = link.send(const ArmCommand(EventType.spn));
      await Future<void>.delayed(Duration.zero);
      expect(link.written, ['C,1,PAT,OK', 'C,2,ARM,SPN']);
      link.handleLine('A,1,OK');
      link.handleLine('A,2,ERR');
      expect(await f1, AckResult.ok);
      expect(await f2, AckResult.err);
      expect(await link.send(const VibCommand(100)), AckResult.timeout);
    });

    test('끊긴 링크로는 보내지 않음', () async {
      final link = _RecordingLink();
      await link.disconnect();
      expect(await link.send(const LedCommand.off()), AckResult.notSent);
      expect(link.written, isEmpty);
    });
  });

  group('VirtualBall', () {
    test('버튼 → 실제와 같은 이벤트, 명령 → OK 응답', () async {
      final ball = VirtualBall(slot: 'B');
      final got = <BallEvent>[];
      final sub = ball.events.listen(got.add);
      ball
        ..shake()
        ..move()
        ..stop()
        ..stillBreak()
        ..spin()
        ..impact(2.5)
        ..throwBall();
      await Future<void>.delayed(Duration.zero);
      expect(got.map((e) => e.type), EventType.values);
      expect(got.map((e) => e.seq), [1, 2, 3, 4, 5, 6, 7]);
      expect(ball.status?.firmware, 'virtual');
      expect(await ball.send(const PatCommand(BallPattern.capture)), AckResult.ok);
      expect(ball.lastOutput, 'PAT CAPTURE');
      await sub.cancel();
    });
  });

  test('cancelAll은 기다리던 명령을 notSent로 끝냄', () async {
    final t = CommandTracker();
    final f = t.wait(t.nextId());
    t.cancelAll();
    expect(await f.timeout(const Duration(seconds: 1)), AckResult.notSent);
  });
}
