// 공 탭: 연결된 공이 없을 때도 카드와 '공 연결하기'가 보여야 한다.

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/ball/ball_link.dart';
import 'package:smartball_app/ball/ball_manager.dart';
import 'package:smartball_app/protocol/messages.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/demo.dart' show demoProfiles;
import 'package:smartball_app/ui/tabs/ball_tab.dart';
import 'package:smartball_app/ui/welcome_screen.dart';

/// 명령을 받으면 답하거나([answers]) 답하지 않는 공.
class _FakeBall extends BallLink {
  _FakeBall({this.answers = true, this.chip})
      : super(
            slot: 'A',
            name: 'SmartBall-A',
            ackTimeout: const Duration(milliseconds: 200)) {
    setState(LinkState.connected);
  }
  final bool answers;
  final String? chip;
  final lines = <String>[];

  @override
  bool get isVirtual => false;
  @override
  String? get chipId => chip;
  @override
  Future<void> writeLine(String line) async {
    lines.add(line);
    if (answers) handleLine('A,${line.split(',')[1]},OK');
  }

  @override
  Future<void> disconnect() async => setState(LinkState.disconnected);
}

ScanResult _found(String id, String name) => ScanResult(
      device: BluetoothDevice.fromId(id),
      advertisementData: AdvertisementData(
          advName: name,
          txPowerLevel: null,
          appearance: null,
          connectable: true,
          manufacturerData: const {},
          serviceData: const {},
          serviceUuids: const []),
      rssi: -50,
      timeStamp: DateTime(2026),
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.demo = false;
    await app.settings.clearAll();
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: BallTab(demoProfiles: demoProfiles))));
    await t.pump(const Duration(milliseconds: 500));
  }

  testWidgets('공이 없어도 찾기와 공 연결하기가 보인다', (t) async {
    await open(t);
    expect(t.takeException(), isNull);
    expect(find.text('연결 안 됨'), findsOneWidget);
    expect(find.text('찾기'), findsOneWidget);
    expect(find.text('공 연결하기'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('연결이 끊겨도 화면이 비지 않는다', (t) async {
    await t.runAsync(() => app.balls.addVirtual('A'));
    await open(t);
    expect(find.text('연결됨'), findsOneWidget);
    await t.runAsync(() => app.balls.remove('A'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(t.takeException(), isNull);
    expect(find.text('연결됨'), findsNothing);
    expect(find.text('공 연결하기'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  for (final (answers, text) in [(true, '공이 받았어요'), (false, '공이 답하지 않아요')]) {
    testWidgets('색을 누르면 "$text"', (t) async {
      final ball = _FakeBall(answers: answers);
      await t.runAsync(() => app.balls.put(ball));
      await open(t);
      expect(find.text(text), findsNothing);
      await t.tap(find.bySemanticsLabel('초록'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(ball.lines.single, 'C,1,LED,0,255,110');
      expect(find.text(text), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => app.balls.remove('A'));
    });
  }

  testWidgets('켜진 색을 다시 누르면 꺼지고, 또 누르면 켜진다', (t) async {
    final ball = _FakeBall();
    await t.runAsync(() => app.balls.put(ball));
    await open(t);
    Future<void> tap(String label) async {
      await t.tap(find.bySemanticsLabel(label));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    await tap('초록');
    expect(find.text('공 빛 · 다시 누르면 꺼져요'), findsOneWidget);
    await tap('초록 끄기');
    expect(find.text('공 빛 바꾸기'), findsOneWidget);
    await tap('초록');
    await tap('파랑'); // 다른 색은 끄지 않고 바로 바꾼다
    await tap('파랑 끄기');
    expect(ball.lines.map((l) => l.split(',').skip(2).join(',')), [
      'LED,0,255,110',
      'LED,0,0,0',
      'LED,0,255,110',
      'LED,0,90,255',
      'LED,0,0,0',
    ]);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => app.balls.remove('A'));
  });

  testWidgets('게임이 빛을 끈 뒤에는 같은 색이 다시 켜진다', (t) async {
    final ball = _FakeBall();
    await t.runAsync(() => app.balls.put(ball));
    await open(t);
    await t.tap(find.bySemanticsLabel('초록'));
    await t.pump(const Duration(milliseconds: 300));
    await t.runAsync(() => ball.send(const LedCommand.off()));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.bySemanticsLabel('초록'));
    await t.pump(const Duration(milliseconds: 300));
    expect(ball.lines.last, 'C,3,LED,0,255,110');
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => app.balls.remove('A'));
  });

  test('공이 못 받은 빛은 켜진 것으로 치지 않는다', () async {
    const green = LedCommand(0, 255, 110);
    final deaf = _FakeBall(answers: false);
    await deaf.send(green);
    expect(deaf.light, isNull);
    final ball = _FakeBall();
    await ball.send(green);
    await ball.send(const PatCommand(BallPattern.ok)); // 반짝인 뒤 돌아온다
    expect(ball.light, green);
    await ball.disconnect();
    expect(ball.light, isNull); // 공은 끊기면 빛을 끈다
  });

  for (final (line, percent, text) in [
    ('S,0A1B,4.2.0,40,1', '40%', '충전 중'),
    ('S,0A1B,4.2.0,100,2', '100%', '다 찼어요'),
    ('S,0A1B,4.2.0,87,2', '87%', '다 찼어요'),
    ('S,0A1B,4.2.0,88,2', '88%', '숫자는 조금 낮게 나올 수 있어요'),
    ('S,0A1B,4.2.0,88,1', '88%', '거의 다 찼어요'),
    ('S,0A1B,4.2.0,88,0', '88%', '충전 안 하는 중'),
    ('S,0A1B,4.2.0,84,2', '84%', '충전이 멈췄어요'),
    ('S,0A1B,4.2.0,40,2', '40%', '충전이 멈췄어요'),
    ('S,0A1B,4.2.0,40,0', '40%', '충전 안 하는 중'),
    ('S,0A1B,4.1.1,40', '40%', '충전 상태를 알 수 없어요'),
    ('S,0A1B,4.2.0,-1,0', '--%', '배터리 양을 읽지 못했어요'),
    (null, '--%', '배터리 확인하는 중…'),
  ]) {
    testWidgets('배터리 칸: $line → $percent $text', (t) async {
      final ball = _FakeBall();
      if (line != null) ball.handleLine(line);
      await t.runAsync(() => app.balls.put(ball));
      await open(t);
      expect(find.text(percent), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => app.balls.remove('A'));
    });
  }

  testWidgets('다시 잇는 중에는 그렇게 보이고, 그만을 누르면 멈춘다', (t) async {
    final ball = _FakeBall(chip: 'chip-1');
    await t.runAsync(() => app.balls.put(ball));
    await open(t);
    ball.setState(LinkState.connecting);
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('연결하는 중…'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      await t.tap(find.text('그만'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    expect(app.balls.link('A'), isNull);
    await t.pumpWidget(const SizedBox());
  });

  test('다 찰 때까지 남은 시간', () {
    expect(chargeLeft(0, lightOn: false), '다 차려면 약 4시간 50분');
    expect(chargeLeft(40, lightOn: false), '다 차려면 약 2시간 40분');
    expect(chargeLeft(79, lightOn: false), '다 차려면 약 30분');
    expect(chargeLeft(84, lightOn: false), '다 차려면 약 10분');
    expect(chargeLeft(85, lightOn: false), '거의 다 찼어요');
    expect(chargeLeft(100, lightOn: false), '거의 다 찼어요');
    expect(chargeLeft(40, lightOn: true), '빛을 끄면 더 빨리 차요');
  });

  testWidgets('충전 중일 때만 남은 시간이 보인다', (t) async {
    final ball = _FakeBall()..handleLine('S,0A1B,4.2.0,40,1');
    await t.runAsync(() => app.balls.put(ball));
    await open(t);
    expect(find.text('다 차려면 약 2시간 40분'), findsOneWidget);
    ball.handleLine('S,0A1B,4.2.0,40,0');
    await t.pump(const Duration(milliseconds: 100));
    await t.pump();
    expect(find.textContaining('다 차려면'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => app.balls.remove('A'));
  });

  test('이미 연결된 공은 검색 결과에서 빠진다', () async {
    final m = BallManager();
    final results = [_found('chip-1', 'SmartBall-A'), _found('chip-2', 'SmartBall-B'), _found('x', 'TV')];
    expect(m.newBalls(results).map((r) => r.device.remoteId.str), ['chip-1', 'chip-2']);
    await m.put(_FakeBall(chip: 'chip-1'));
    expect(m.newBalls(results).map((r) => r.device.remoteId.str), ['chip-2']);
  });

  testWidgets('처음 연결한 공을 새 공으로 알아본다', (t) async {
    app.demo = true; // 진짜 블루투스 찾기는 하지 않는다
    final ball = _FakeBall(chip: 'chip-1');
    await t.pumpWidget(const MaterialApp(home: WelcomeScreen(addBall: true)));
    await t.pump(const Duration(milliseconds: 100));
    await t.runAsync(() => app.balls.put(ball));
    await t.pump(const Duration(milliseconds: 100));
    // 새 공으로 알아보면 바로 '반짝' 신호를 보낸다
    expect(ball.lines, ['C,1,PAT,OK']);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => app.balls.remove('A'));
  });

  test('연결하고 나면 그 공은 찾은 목록에서도 빠진다', () async {
    final m = BallManager();
    m.scanResults = [_found('chip-1', 'SmartBall-A')];
    await m.put(_FakeBall(chip: 'chip-1'));
    expect(m.scanResults, isEmpty);
    await m.connect(_found('chip-1', 'SmartBall-A'));
    expect(m.link('B'), isNull);
    expect(m.error, isNull);
  });
}
