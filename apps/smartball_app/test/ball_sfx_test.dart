// 공 효과음: 소리 모양, 말과 겹칠 때, 게임 순간마다 맞는 소리.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/ball/ball_link.dart';
import 'package:smartball_app/ball/ball_sfx.dart';
import 'package:smartball_app/ball/ball_voice.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/play/game_runner.dart';

import 'fakes.dart';

class _Ball extends BallLink {
  _Ball() : super(slot: 'A', name: 'SmartBall-A') {
    setState(LinkState.connected);
  }
  final audio = <Uint8List>[];
  final lines = <String>[];
  @override
  bool get canSpeak => true;
  @override
  bool get isVirtual => false;
  @override
  Future<void> writeAudio(Uint8List p) async => audio.add(p);
  @override
  Future<void> writeLine(String line) async {
    lines.add(line);
    handleLine('A,${line.split(',')[1]},OK');
  }

  @override
  Future<void> disconnect() async => setState(LinkState.disconnected);

  /// 마지막 시작 뒤에 온 소리가 [pcm]인지.
  bool lastIs(Int16List pcm) {
    final from = audio.lastIndexWhere((p) => p[0] == 0);
    final got = [for (final p in audio.sublist(from + 1)) if (p[0] == 1) p];
    final want = voicePackets(pcm);
    if (got.isEmpty || got.length > want.length) return false;
    for (var i = 0; i < got.length; i++) {
      for (var k = 0; k < got[i].length; k++) {
        if (got[i][k] != want[i][k]) return false;
      }
    }
    return true;
  }
}

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('모든 소리가 크고, 자르지 않고, 딱 소리 없이 끝난다', () {
    for (final s in Sfx.values) {
      final p = s.pcm;
      final top = p.map((v) => v.abs()).reduce(math.max);
      expect(top, inInclusiveRange(32000, 32767), reason: s.label);
      // 스피커(8Ω 1 W)에 들어가는 힘: 앰프는 배터리 전압 3.7 V에서 잘린다
      final watts = p.fold<double>(
              0,
              (a, v) =>
                  a + math.pow(math.min(v.abs() / 32768 * .9 * 5.07, 3.7), 2)) /
          p.length /
          8;
      expect(watts, lessThan(s == Sfx.music ? .6 : .9), reason: s.label);
      expect(p.first.abs(), lessThan(800), reason: s.label);
      if (s != Sfx.music) {
        expect(p.last.abs(), lessThan(800), reason: s.label);
        expect(p.length / ballVoiceRate, lessThan(1.3), reason: s.label);
      }
    }
    // 폭탄 째깍은 가장 빠를 때 0.3초 간격
    expect(Sfx.tick.pcm.length / ballVoiceRate, lessThan(.1));
    expect(musicFor(const Duration(seconds: 10)).length, 10 * ballVoiceRate);
  });

  group('말과 함께', () {
    late _Ball ball;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      app.demo = false;
      await app.settings.clearAll();
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      // 0.6초짜리 말
      m.setMockMethodCallHandler(const MethodChannel('smartball/voice'),
          (c) async => Uint8List.sublistView(Int16List.fromList([
                for (var i = 0; i < 9600; i++)
                  (math.sin(i * .4) * 12000).round()
              ])));
      m.setMockMethodCallHandler(
          const MethodChannel('flutter_tts'), (c) async => 1);
      ball = _Ball();
      await app.balls.put(ball);
    });
    tearDown(() async {
      await app.speech.stop();
      await app.balls.remove('A');
    });

    test('효과음 바로 뒤의 말은 효과음이 끝난 뒤에 나온다', () async {
      unawaited(app.speech.effect(ball, Sfx.good));
      final said = app.speech.say('성공!');
      await _wait(100);
      expect(ball.lastIs(Sfx.good.pcm), isTrue);
      await said;
      expect(ball.lastIs(Sfx.good.pcm), isFalse);
      expect(ball.audio.where((p) => p[0] == 0).length, 2);
    });

    test('말하는 중에는 작은 소리는 섞고 큰 소리는 말을 끊는다', () async {
      final said = app.speech.say('째깍째깍');
      await _wait(100);
      final n = ball.audio.length;
      await app.speech.effect(ball, Sfx.tick);
      expect(ball.audio.length, n);
      expect(ball.lines.single, 'C,1,BEEP,2200,60');
      unawaited(app.speech.effect(ball, Sfx.boom));
      await said;
      expect(app.speech.speaking.value, isFalse);
      expect(ball.lastIs(Sfx.boom.pcm), isTrue);
    });

    test('음악은 말이 끝난 뒤 나오고, 멈춰 소리가 바로 자른다', () async {
      final said = app.speech.say('음악 시작!');
      unawaited(app.speech.music([ball], const Duration(seconds: 5)));
      await said;
      final starts = ball.audio.where((p) => p[0] == 0).length;
      expect(starts, 1);
      await _wait(150);
      expect(ball.audio.where((p) => p[0] == 0).length, 2);
      unawaited(app.speech.effect(ball, Sfx.freeze));
      app.speech.stopMusic(); // 효과음까지 끄면 안 된다
      await _wait(50);
      expect(ball.lastIs(Sfx.freeze.pcm), isTrue);
    });

    test('소리를 끄거나 배터리가 적으면 조용하다', () async {
      await app.settings.setSound(false);
      await app.speech.effect(ball, Sfx.win);
      await app.settings.setSound(true);
      ball.handleLine('S,0A1B,4.1.0,4');
      await app.speech.effect(ball, Sfx.win);
      expect(ball.audio, isEmpty);
    });

    test('게임 순간마다 맞는 소리', () async {
      final r = GameRunner(
          ruleFor('freeze',
              params: {'play_s': 5, 'hold_s': 3}, rounds: 1, players: {'count': 1}),
          links: {'A': ball});
      final e = r.engine;
      r.start();
      await _wait(700); // 라운드 안내 말
      await app.speech.stop();
      r.act('start');
      expect(e.phase, 'music');
      await app.speech.stop(); // "음악 시작!" 말은 건너뛰고
      unawaited(app.speech.music([ball], const Duration(seconds: 5)));
      await _wait(50);
      expect(ball.audio.last[0], isNot(0));
      e.tick(e.now + const Duration(seconds: 6));
      expect(e.phase, 'hold');
      await _wait(20);
      expect(ball.lastIs(Sfx.freeze.pcm), isTrue);
      e.tick(e.now + const Duration(seconds: 6));
      expect(e.finished, isTrue);
      await _wait(20);
      expect(ball.lastIs(Sfx.win.pcm), isTrue);
      r.dispose();
    });
  });
}
