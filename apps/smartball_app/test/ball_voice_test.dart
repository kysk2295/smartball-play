// 공 스피커로 말하기: 묶음 모양, 순서와 속도, 멈추기, 폰으로 대신 말하기.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/ball/ball_link.dart';
import 'package:smartball_app/ball/ball_voice.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/demo.dart' show demoProfiles;
import 'package:smartball_app/ui/tabs/ball_tab.dart';

class _TalkingBall extends BallLink {
  _TalkingBall({this.canSpeak = true}) : super(slot: 'A', name: 'SmartBall-A') {
    setState(LinkState.connected);
  }
  @override
  final bool canSpeak;
  final audio = <Uint8List>[];
  final lines = <String>[];

  List<int> get kinds => [for (final p in audio) p[0]];
  int get dataCount => kinds.where((k) => k == 1).length;

  @override
  bool get isVirtual => false;
  @override
  Future<void> writeAudio(Uint8List packet) async => audio.add(packet);
  @override
  Future<void> writeLine(String line) async {
    lines.add(line);
    handleLine('A,${line.split(',')[1]},OK');
  }

  @override
  Future<void> disconnect() async => setState(LinkState.disconnected);
}

Int16List _tone(int n) => Int16List.fromList([
      for (var i = 0; i < n; i++)
        (math.sin(2 * math.pi * 440 * i / ballVoiceRate) * 12000).round()
    ]);

const _maker = MethodChannel('smartball/voice');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('풀기가 펌웨어와 같다', () {
    // firmware/SmartBallPhase4Game/test/host_test.cpp testSound와 같은 값
    const bytes = [0x77, 0x77, 0x77, 0x77, 0x35, 0x90, 0xDA, 0x8E];
    const want = [11, 41, 104, 240, 533, 1164, 2521, 5431, 10004, 14264, 14817, 13308, 11021, 6448, -1466, -2544];
    final d = Adpcm();
    expect([
      for (var i = 0; i < 16; i++)
        d.decode(i.isOdd ? bytes[i ~/ 2] >> 4 : bytes[i ~/ 2] & 15)
    ], want);
  });

  test('묶음마다 혼자 풀 수 있고 원래 소리와 비슷하다', () {
    final pcm = _tone(1001);
    final packets = voicePackets(pcm);
    expect(packets.length, 3);
    expect(packets.first.length, 182);
    expect([for (final p in packets) p[1]], [0, 1, 2]);
    var at = 0;
    var err = 0.0, power = 0.0;
    for (final p in packets) {
      final d = Adpcm()
        ..pred = ByteData.sublistView(p).getInt16(2, Endian.little)
        ..index = p[4];
      for (var i = 0; i < (p.length - 5) * 2 && at < pcm.length; i++, at++) {
        final v = d.decode(i.isOdd ? p[5 + i ~/ 2] >> 4 : p[5 + i ~/ 2] & 15);
        err += math.pow(v - pcm[at], 2);
        power += pcm[at] * pcm[at];
      }
    }
    expect(at, 1001);
    expect(err / power, lessThan(0.01));
  });

  test('작은 스피커용: 낮은 소리를 줄이고 말소리를 키우되 넘치지 않는다', () {
    double rms(List<int> v) =>
        math.sqrt(v.fold<double>(0, (a, s) => a + s * s) / v.length);
    Int16List wave(double hz, double amp) => Int16List.fromList([
          for (var i = 0; i < 16000; i++)
            (math.sin(2 * math.pi * hz * i / ballVoiceRate) * amp).round()
        ]);
    // 150 Hz가 2 kHz보다 10배 클 때, 2 kHz의 비중이 훨씬 커진다
    final low = wave(150, 10000), high = wave(2000, 1000);
    final both = Int16List.fromList(
        [for (var i = 0; i < 16000; i++) low[i] + high[i]]);
    final out = forSmallSpeaker(both);
    double at(double hz, List<int> v) {
      var s = 0.0, c = 0.0;
      for (var i = 4000; i < 12000; i++) {
        s += v[i] * math.sin(2 * math.pi * hz * i / ballVoiceRate);
        c += v[i] * math.cos(2 * math.pi * hz * i / ballVoiceRate);
      }
      return math.sqrt(s * s + c * c) / 4000;
    }

    double share(List<int> v) => at(2000, v) / at(150, v);
    expect(share(out), greaterThan(3 * share(both)));
    expect(at(2000, out), greaterThan(2 * at(2000, both)));
    // 조용한 목소리와 큰 목소리가 비슷한 크기로 나온다
    final quiet = rms(forSmallSpeaker(wave(1000, 300)));
    final loud = rms(forSmallSpeaker(wave(1000, 30000)));
    expect(quiet / loud, closeTo(1, 0.1));
    expect(loud, greaterThan(9000));
    expect(out.map((v) => v.abs()).reduce(math.max), lessThanOrEqualTo(32767));
    expect(forSmallSpeaker(Int16List(3)), [0, 0, 0]);
    expect(isSilent(Int16List(3)), isTrue);
    expect(isSilent(high), isFalse);
  });

  test('공 버퍼가 넘치지 않는 속도로 보내고 다 나올 때까지 기다린다', () {
    fakeAsync((a) {
      final ball = _TalkingBall();
      bool? done;
      BallVoice(stopwatch: () => a.getClock(DateTime(2026)).stopwatch())
          .play(ball, _tone(ballVoiceRate * 10)).then((v) => done = v);
      a.flushMicrotasks();
      // 2.5초치만 먼저 (묶음 하나 = 354샘플)
      expect(ball.dataCount, inInclusiveRange(110, 116));
      a.elapse(const Duration(seconds: 5));
      expect(ball.dataCount, lessThanOrEqualTo(7.6 * ballVoiceRate / 354));
      expect(done, isNull);
      a.elapse(const Duration(seconds: 6));
      expect(ball.kinds.first, 0);
      expect(ball.kinds.last, 2);
      expect(ball.dataCount, (ballVoiceRate * 10 / 354).ceil());
      expect(done, isTrue);
    }, initialTime: DateTime(2026));
  });

  test('멈추면 공을 바로 조용히 시킨다', () {
    fakeAsync((a) {
      final ball = _TalkingBall();
      final v =
          BallVoice(stopwatch: () => a.getClock(DateTime(2026)).stopwatch());
      bool? done;
      v.play(ball, _tone(ballVoiceRate * 8)).then((r) => done = r);
      a.flushMicrotasks();
      final sent = ball.dataCount;
      v.stop();
      a.elapse(const Duration(seconds: 10));
      expect(ball.dataCount, sent);
      expect(ball.kinds.sublist(ball.kinds.length - 2), [0, 2]);
      expect(done, isFalse);
    }, initialTime: DateTime(2026));
  });

  group('앱에서', () {
    final asked = <String>[], phone = <String>[];
    Uint8List? made;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      app.demo = false;
      await app.settings.clearAll();
      asked.clear();
      phone.clear();
      made = Uint8List.sublistView(_tone(800));
      final m = TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(_maker, (c) async {
        asked.add(c.arguments as String);
        return made;
      });
      m.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (c) async {
        if (c.method == 'speak') phone.add('${c.arguments}');
        return 1;
      });
    });
    tearDown(() => app.balls.remove('A'));

    test('안내 목소리가 공에서 난다', () async {
      final ball = _TalkingBall();
      await app.balls.put(ball);
      await app.speech.say('시작!');
      expect(asked, ['시작!']);
      expect(ball.kinds.last, 2);
      expect(phone, isEmpty);
      expect(app.speech.speaking.value, isFalse);
    });

    test('끄거나, 소리 없는 공이거나, 못 만들면 폰으로 말한다', () async {
      final ball = _TalkingBall();
      await app.balls.put(ball);
      await app.settings.setBallVoice(false);
      await app.speech.say('하나');
      await app.settings.setBallVoice(true);
      made = Uint8List(1600); // 폰이 빈 소리를 만든 경우
      await app.speech.say('둘');
      made = null;
      await app.speech.say('둘 반');
      await app.balls.put(_TalkingBall(canSpeak: false));
      await app.speech.say('셋');
      expect(phone.length, 4);
      expect(ball.dataCount, 0);
      await app.settings.setSound(false);
      await app.speech.say('넷');
      expect(phone.length, 4);
    });

    Future<void> open(WidgetTester t) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(body: BallTab(demoProfiles: demoProfiles))));
      await t.pump(const Duration(milliseconds: 500));
    }

    testWidgets('배터리가 적으면 알려 주고 폰으로 말한다', (t) async {
      final ball = _TalkingBall();
      await t.runAsync(() => app.balls.put(ball));
      ball.handleLine('S,0A1B,4.1.0,6');
      expect(app.talkingBall, ball);
      ball.handleLine('S,0A1B,4.1.0,5');
      expect(app.talkingBall, isNull);
      await open(t);
      expect(find.textContaining('빛과 소리를 껐어요'), findsOneWidget);
      expect(find.textContaining('5%'), findsOneWidget);
      ball.handleLine('S,0A1B,4.1.0,-1');
      await t.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('빛과 소리를 껐어요'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('삐 소리와 따라 말하기 단추', (t) async {
      final ball = _TalkingBall();
      await t.runAsync(() => app.balls.put(ball));
      await open(t);
      await t.tap(find.text('삐 소리'));
      await t.pump(const Duration(milliseconds: 100));
      expect(ball.lines.single, 'C,1,BEEP,1500,300');
      expect(find.text('삐 소리를 보냈어요'), findsOneWidget);
      await t.tap(find.text('따라 말하기'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '반가워');
      await t.tap(find.text('말하기'));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(seconds: 2));
      expect(asked, ['반가워']);
      expect(ball.dataCount, 3);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('예전 프로그램이 든 공이면 단추 대신 안내', (t) async {
      await t.runAsync(() => app.balls.put(_TalkingBall(canSpeak: false)));
      await open(t);
      expect(find.text('삐 소리'), findsNothing);
      expect(find.text('공 프로그램을 새로 넣으면 소리가 나요'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });
}
