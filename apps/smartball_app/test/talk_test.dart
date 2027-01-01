// 공이랑 이야기: 듣기 → 생각 → 말하기 되풀이, 흔들면 다시 듣기, 게임으로 넘어가기, 공 빛.

import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/ball/virtual_ball.dart';
import 'package:smartball_app/services/api_client.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/demo.dart';
import 'package:smartball_app/ui/home/voice_flow.dart';
import 'package:smartball_app/ui/shell.dart';
import 'package:smartball_app/ui/talk/ears.dart';
import 'package:smartball_app/ui/talk/talk_flow.dart';
import 'package:smartball_app/ui/talk/talk_screen.dart';

import 'package:smartball_app/ui/widgets.dart';

import 'shot_helper.dart';

/// 시험이 시키는 대로 듣는 귀.
class FakeEars implements Ears {
  final jobs = <Completer<String?>>[];
  ValueChanged<String>? _onWords;
  int cancels = 0;

  @override
  Future<String?> hear(
      {required ValueChanged<String> onWords,
      required ValueChanged<double> onLevel}) {
    _onWords = onWords;
    jobs.add(Completer());
    return jobs.last.future;
  }

  void partial(String s) => _onWords!(s);
  Future<void> done(String? s) async {
    jobs.last.complete(s);
    await pumpEventQueue();
  }

  @override
  Future<void> finish() async {}
  @override
  void cancel() => cancels++;
}

class Rig {
  Rig(this.answers, {Future<void> Function(String)? say}) {
    flow = TalkFlow(
      ears: ears,
      ask: (lines) async {
        asked
            .add([for (final l in lines) '${l.child ? '아이' : '공'}: ${l.text}']);
        final a = answers.removeAt(0);
        return a is TalkAnswer ? a : throw a;
      },
      say: say ?? (t) async => said.add(t),
      send: (c) => sent.add(c.body),
    );
  }
  final List<Object> answers;
  final ears = FakeEars();
  final asked = <List<String>>[];
  final said = <String>[], sent = <String>[];
  late final TalkFlow flow;
}

const _blue = 'LED,0,90,255', _purple = 'LED,140,60,255', _off = 'LED,0,0,0';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    app.demo = true;
    voiceFlow
      ..phase = VoicePhase.idle
      ..notice = null;
  });

  test('인사하고, 듣고, 답하고, 다시 듣는다', () async {
    final r = Rig([
      const TalkAnswer(reply: '우와, 이겼어?', light: 'green'),
      const TalkAnswer(reply: '최고다!', light: 'yellow', buzz: true),
    ]);
    unawaited(r.flow.open());
    await pumpEventQueue();
    expect(TalkFlow.greetings, contains(r.said.single));
    expect(r.flow.phase, TalkPhase.listening);
    expect(r.sent.last, _blue);

    r.ears.partial('오늘 축');
    expect(r.flow.heard, '오늘 축');
    r.sent.clear();
    await r.ears.done('오늘 축구 했어');
    expect(r.sent, [_purple, 'LED,20,220,80', _blue],
        reason: '생각 → 대답 → 다시 듣기');
    expect(r.flow.phase, TalkPhase.listening);
    expect(r.flow.heard, '');

    await r.ears.done('응 삼 대 이로');
    expect(r.said.last, '최고다!');
    expect(r.sent, contains('VIB,180'));
    expect(r.asked.last, [
      '공: ${r.said.first}', '아이: 오늘 축구 했어', '공: 우와, 이겼어?', '아이: 응 삼 대 이로' //
    ]);
    r.flow.dispose();
  });

  test('말이 없으면 쉬고, 흔들면 다시 듣는다. 인사한 뒤에는 흔들어도 안 듣는다', () async {
    final r =
        Rig([const TalkAnswer(reply: '잘 가!', light: 'purple', end: true)]);
    unawaited(r.flow.listen());
    r.flow.onShake();
    expect(r.ears.jobs, hasLength(1), reason: '이미 듣는 중');
    await r.ears.done('');
    expect(r.flow.phase, TalkPhase.rest);
    expect(r.sent.last, _off);

    r.flow.onShake();
    expect(r.flow.phase, TalkPhase.listening);
    await r.ears.done('이제 그만할래');
    expect(r.said, ['잘 가!']);
    expect(r.flow.phase, TalkPhase.rest);
    expect(r.sent.last, _off);

    r.flow.onShake();
    expect(r.flow.phase, TalkPhase.rest);
    unawaited(r.flow.listen()); // 누르면 다시
    expect(r.flow.phase, TalkPhase.listening);
    r.flow.dispose();
  });

  test('살살 흔들면(잇달아 부딪힘 두 번) 다시 듣고, 한 번 내려놓은 것으로는 안 듣는다', () {
    fakeAsync((a) {
      final r = Rig([]);
      r.flow.onBump();
      a.elapse(const Duration(milliseconds: 2500));
      r.flow.onBump();
      expect(r.flow.phase, TalkPhase.rest, reason: '2.5초 떨어진 두 번');
      a.elapse(const Duration(milliseconds: 570));
      r.flow.onBump();
      expect(r.flow.phase, TalkPhase.listening);
      r.flow.dispose();
      expect(a.pendingTimers, isEmpty);
    });
  });

  test('부탁한 빛은 듣는 동안에도 그대로, 다른 색을 부탁하면 바뀐다', () async {
    final r = Rig([
      const TalkAnswer(reply: '빨간 빛이야!', light: 'red', keepLight: true),
      const TalkAnswer(reply: '응, 예쁘지?', light: 'pink'),
      const TalkAnswer(reply: '불 껐어.', light: 'off', keepLight: true),
    ]);
    unawaited(r.flow.listen());
    r.sent.clear();
    await r.ears.done('빨간색으로 빛나 봐');
    expect(r.sent, [_purple, 'LED,255,25,15', 'LED,255,25,15']);
    r.sent.clear();
    await r.ears.done('예쁘다');
    expect(r.sent.toSet(), {'LED,255,25,15'});
    await r.ears.done('이제 꺼 줘');
    expect(r.sent.last, _off);
    expect(r.flow.light, isNull);
    expect(r.flow.phase, TalkPhase.listening);
    r.flow.dispose();
  });

  testWidgets('무지개는 색이 돌아가고, 끝내면 멈춘다', (t) async {
    final talking = Completer<void>();
    final r = Rig(
        [const TalkAnswer(reply: '짜잔!', light: 'rainbow', keepLight: true)],
        say: (_) => talking.future);
    unawaited(r.flow.ask('무지개 보여 줘'));
    await t.pump(const Duration(milliseconds: 1900));
    expect(r.sent.toSet().length, greaterThanOrEqualTo(4));
    r.flow.close();
    final n = r.sent.length;
    expect(r.sent.last, _off);
    await t.pump(const Duration(seconds: 3));
    talking.complete();
    await t.pump();
    expect(r.sent, hasLength(n), reason: '닫은 뒤에는 공에 아무것도 안 보낸다');
    r.flow.dispose();
    expect(r.sent, hasLength(n));
  });

  test('서버에 못 닿으면 말로 알려 주고 쉰다', () async {
    final r = Rig([OfflineException('no route')]);
    await r.flow.ask('안녕');
    expect(r.said.single, contains('연결이 안 되나 봐'));
    expect(r.flow.phase, TalkPhase.rest);
    r.flow.dispose();
  });

  test('마이크를 못 쓰면 카드, 글로는 이야기할 수 있다', () async {
    final r = Rig([const TalkAnswer(reply: '안녕!')]);
    unawaited(r.flow.listen());
    await r.ears.done(null);
    expect(r.flow.micOff, isTrue);
    r.flow.onShake();
    expect(r.flow.phase, TalkPhase.rest);
    unawaited(r.flow.ask('안녕'));
    await pumpEventQueue();
    expect(r.said, ['안녕!']);
    r.flow.dispose();
  });

  test('말하는 중에 끼어들면 늦게 온 답은 버린다', () async {
    final slow = Completer<TalkAnswer>();
    final said = <String>[];
    final ears = FakeEars();
    final flow = TalkFlow(
        ears: ears,
        ask: (_) => slow.future,
        say: (t) async => said.add(t),
        send: (_) {});
    unawaited(flow.ask('긴 이야기 해 줘'));
    flow.rest();
    slow.complete(const TalkAnswer(reply: '옛날 옛날에'));
    await pumpEventQueue();
    expect(said, isEmpty);
    expect(flow.phase, TalkPhase.rest);
    flow.dispose();
  });

  test('오래 이야기해도 마지막 ${TalkFlow.memory}줄만 보낸다', () async {
    final r = Rig([for (var i = 0; i < 12; i++) TalkAnswer(reply: '답 $i')]);
    for (var i = 0; i < 12; i++) {
      unawaited(r.flow.ask('말 $i'));
      await pumpEventQueue();
    }
    expect(r.asked.last, hasLength(TalkFlow.memory));
    expect(r.asked.last.last, '아이: 말 11');
    r.flow.dispose();
  });

  test('서버로 보내는 모양과 받는 모양', () async {
    late http.Request got;
    Map<String, Object?> body = {
      'reply': '좋아!', 'light': 'green', 'keep_light': false, 'buzz': true, //
      'action': 'make_game', 'game_request': '셋이서 폭탄 돌리기', 'source': 'llm'
    };
    final api = ApiClient('https://x.test', deviceId: 'device-0001',
        client: MockClient((q) async {
      got = q;
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    }));
    const lines = [TalkLine(false, '안녕!'), TalkLine(true, '폭탄 돌리기 하자')];
    var a = await api.talk(lines, battery: 83, charging: false);
    expect(got.url.path, '/v1/chat');
    expect(jsonDecode(got.body), {
      'lines': [
        {'who': 'ball', 'text': '안녕!'},
        {'who': 'child', 'text': '폭탄 돌리기 하자'}
      ],
      'battery': 83, 'charging': false //
    });
    expect((a.reply, a.light, a.buzz, a.end, a.gameRequest),
        ('좋아!', 'green', true, false, '셋이서 폭탄 돌리기'));
    body = {...body, 'action': 'end'};
    a = await api.talk(lines);
    expect((a.end, a.gameRequest), (true, null));
  });

  testWidgets('이야기하는 동안만 화면이 안 꺼지게 한다', (t) async {
    final calls = <Object?>[];
    const channel = MethodChannel('smartball/voice');
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'awake') calls.add(c.arguments);
      return null;
    });
    final r = Rig([]);
    await pumpPhone(t, TalkScreen(flow: r.flow));
    unawaited(r.flow.listen());
    await t.pump();
    expect(calls, [true]);
    await t.runAsync(() => r.ears.done(''));
    await t.pump();
    expect(calls, [true, false]);
    unawaited(r.flow.listen());
    await _close(t); // 이야기 중에 화면을 닫아도 풀린다
    expect(calls, [true, false, true, false]);
    m.setMockMethodCallHandler(channel, null);
  });

  testWidgets('홈 → 공이랑 이야기하기 → 뒤로', (t) async {
    await pumpPhone(t, const AppShell());
    await t.tap(find.text('공이랑 이야기하기'));
    await _settle(t);
    expect(find.text('공이랑 이야기'), findsOneWidget);
    await t.tap(find
        .byWidgetPredicate((w) => w is CircleButton && w.semantics == '뒤로'));
    await _settle(t);
    expect(find.text('공이랑 이야기하기'), findsOneWidget);
    await _close(t);
  });

  testWidgets('게임을 하자고 하면 그 말을 들고 닫힌다 · 공을 흔들면 듣는다', (t) async {
    await t.runAsync(() => app.balls.addVirtual('A'));
    final r = Rig([
      const TalkAnswer(reply: '좋아!', gameRequest: '셋이서 폭탄 돌리기'),
    ]);
    String? game;
    await pumpPhone(
        t,
        Builder(
            builder: (c) => TextButton(
                onPressed: () async => game = await Navigator.of(c)
                    .push<String>(MaterialPageRoute(
                        builder: (_) => TalkScreen(flow: r.flow))),
                child: const Text('열기'))),
        frames: 2);
    await t.tap(find.text('열기'));
    await _settle(t);
    (app.balls.connected.first as VirtualBall).shake();
    await _settle(t);
    expect(r.flow.phase, TalkPhase.listening);
    r.ears.partial('폭탄 돌리기 하자');
    await t.pump();
    expect(find.text('“폭탄 돌리기 하자”'), findsOneWidget);
    await t.runAsync(() => r.ears.done('폭탄 돌리기 하자 우리 셋이야'));
    await _settle(t);
    expect(game, '셋이서 폭탄 돌리기');
    expect(r.sent.last, _off);
    expect(find.text('열기'), findsOneWidget);
    await t.runAsync(() => app.balls.remove('A'));
    await _close(t);
  });

  // SHOTS=1 일 때만 그림으로 남긴다. 평소에는 넘치는 글이 없는지만 본다.
  for (final name in ['Talk', 'TalkListen', 'Main']) {
    testWidgets('화면 $name', (t) async {
      if (shotsOn) await t.runAsync(loadShotFonts);
      await pumpPhone(t, DemoScreen(name: name));
      await saveShot('New$name');
      await _close(t);
    });
  }
}

Future<void> _settle(WidgetTester t, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}
