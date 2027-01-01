// 실제 세상 상태: 인터넷 없음 띠 · 공 없음 알약 · 배터리 알림 · 게임 중 공 끊김 ·
// 오늘 만들기 끝 · 마이크 꺼짐. SHOTS=1 이면 test/shots/Sys*.png 로 찍는다.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/ball/virtual_ball.dart';
import 'package:smartball_app/game/rule.dart';
import 'package:smartball_app/services/api_client.dart';
import 'package:smartball_app/services/app_services.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/home/home_tab.dart';
import 'package:smartball_app/ui/home/voice_flow.dart';
import 'package:smartball_app/ui/play/game_runner.dart';
import 'package:smartball_app/ui/play/play_screen.dart';
import 'package:smartball_app/ui/shell.dart';
import 'package:smartball_app/ui/system_states.dart';
import 'package:smartball_app/ui/welcome_screen.dart';
import 'package:smartball_app/ui/widgets.dart';

import 'fakes.dart';
import 'shot_helper.dart';

Future<void> _settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  expect(f, findsWidgets, reason: '$f 이 화면에 있어야 함');
  await t.tap(f.first, warnIfMissed: false);
  await _settle(t);
}

Finder get _closeBtn =>
    find.byWidgetPredicate((w) => w is CircleButton && w.semantics == '닫기');
Finder get _stage =>
    find.byWidgetPredicate((w) => w is Press && w.semantics == '공을 눌러서 말하기');

Future<void> _clearBalls(WidgetTester t) async {
  await t.runAsync(() async {
    for (final s in ['A', 'B']) {
      await app.balls.remove(s);
    }
  });
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.demo = true;
    app.quotaLeft.value = null;
    app.settings.ballNames = {};
    SysDebug.realBalls = false;
    NetWatch.reset();
    NetWatch.internet = () async => false;
    HomeTab.warnedBattery.clear();
    voiceFlow
      ..phase = VoicePhase.idle
      ..notice = null
      ..issue = null
      ..misses = 0
      ..sttInit = null;
    await loadShotFonts();
  });

  tearDown(() async {
    voiceFlow.sttInit = null;
  });

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('인터넷 없음: 띠가 보이고 "다시 해 보기"가 서버에 다시 묻는다', (t) async {
    var calls = 0;
    Object? answer;
    NetWatch.refresh = () async {
      calls++;
      return answer;
    };
    await t.runAsync(NetWatch.check);
    expect(NetWatch.down.value, isTrue);

    await pumpPhone(t, const AppShell());
    expect(find.text('인터넷이 안 돼서\n기본 게임만 할 수 있어'), findsOneWidget);
    await saveShot('SysHomeOffline');

    answer = 'ok';
    await _tap(t, find.text('다시 해 보기'));
    expect(calls, 2);
    expect(find.text('인터넷이 안 돼서\n기본 게임만 할 수 있어'), findsNothing,
        reason: '다시 닿으면 띠가 사라져야 함');

    // 닫으면 다음 실패 전까지 안 보인다
    NetWatch.markDown();
    await _settle(t);
    await _tap(t, _closeBtn);
    expect(find.text('인터넷이 안 돼서\n기본 게임만 할 수 있어'), findsNothing);
    await close(t);
  });

  testWidgets('인터넷 없음: 말로 만들기 실패 → 안내 카드 → 기본 게임 고르기', (t) async {
    await pumpPhone(t, const AppShell());
    voiceFlow.lastRequest = '폭탄 돌리기 하자';
    voiceFlow.debugFail(OfflineException('no route'));
    await _settle(t);
    expect(voiceFlow.issue, FlowIssue.offline);
    expect(find.text('인터넷이 안 돼'), findsOneWidget);
    expect(find.text('다시 해 보기'), findsOneWidget);
    expect(find.text('인터넷이 안 돼서\n기본 게임만 할 수 있어'), findsNothing,
        reason: '카드가 있으면 띠는 겹치지 않게 숨김');
    await saveShot('SysVoiceOffline');

    await _tap(t, find.text('기본 게임 고르기'));
    expect(voiceFlow.issue, isNull);
    expect(find.text('흔들기 챌린지'), findsWidgets, reason: '게임 탭');
    await close(t);
  });

  testWidgets('서버만 안 됨: 인터넷 탓을 하지 않는다 (띠 · 카드 · 고치기)', (t) async {
    NetWatch.internet = () async => true;
    NetWatch.refresh = () async => null;
    await t.runAsync(NetWatch.check);
    await pumpPhone(t, const AppShell());
    expect(find.text('게임 서버가 쉬고 있어서\n기본 게임만 할 수 있어'), findsOneWidget);
    await saveShot('SysHomeServerDown');

    voiceFlow.lastRequest = '폭탄 돌리기 하자';
    await voiceFlow.debugFail(OfflineException('timeout'));
    await _settle(t);
    expect(voiceFlow.issue, FlowIssue.offline);
    expect(find.text('게임 서버가 쉬고 있어'), findsOneWidget);
    expect(find.textContaining('인터넷이 안 돼'), findsNothing);
    await saveShot('SysVoiceServerDown');

    // 게임을 고치다가 끊겨도 같은 말
    voiceFlow.showRule(ruleFor('bomb-pass'));
    await voiceFlow.debugFail(OfflineException('timeout'), backToCard: true);
    await _settle(t);
    expect(find.textContaining('게임 서버가 쉬고 있어서 못 고쳤어'), findsOneWidget);
    voiceFlow.clearIssue();

    // 다음에는 인터넷이 끊기면 다시 인터넷이라고 말한다
    NetWatch.internet = () async => false;
    await NetWatch.markDown();
    expect(NetWatch.serverOnly.value, isFalse);
    await close(t);
  });

  test('인터넷을 확인하는 사이 서버에 다시 닿으면 띠를 띄우지 않는다', () async {
    final slow = Completer<bool>();
    NetWatch.internet = () => slow.future;
    final marking = NetWatch.markDown();
    NetWatch.markUp();
    slow.complete(false);
    await marking;
    expect(NetWatch.down.value, isFalse);
  });

  testWidgets('공 없음: 흐린 공 + "공 찾기" → 연결 화면', (t) async {
    SysDebug.realBalls = true;
    await _clearBalls(t);
    await pumpPhone(t, const AppShell());
    expect(find.text('공 찾기'), findsOneWidget);
    expect(find.text('+ 공 B'), findsNothing);
    await saveShot('SysHomeNoBall');

    await t.tap(find.text('공 찾기'));
    await _settle(t);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('공 이름과 배터리 부족 알림 (한 번만)', (t) async {
    SysDebug.realBalls = true;
    await _clearBalls(t);
    await t.runAsync(() async {
      await app.settings.setBallName(slot: 'A', name: '콩이');
      await app.balls.addVirtual('A');
    });
    await pumpPhone(t, const AppShell(), frames: 4);
    expect(find.text('콩이 가상'), findsOneWidget, reason: '고정 "공 A" 대신 별명');
    expect(find.textContaining('배터리가 얼마 안 남았어'), findsNothing,
        reason: '가상 공(-1)은 알리지 않음');

    final ball = app.balls.link('A') as VirtualBall;
    ball.handleLine('S,beef,1.0,15');
    await _settle(t, 4);
    expect(find.text('콩이 배터리가 얼마 안 남았어.\n충전 받침대에 올려 줘'), findsOneWidget);
    await saveShot('SysLowBattery');

    await _tap(t, _closeBtn.first);
    ball.handleLine('S,beef,1.0,12');
    await _settle(t, 4);
    expect(find.textContaining('배터리가 얼마 안 남았어'), findsNothing,
        reason: '이번 실행에서 한 번만');
    await close(t);
    await _clearBalls(t);
  });

  testWidgets('오늘 만들기 끝: 마이크를 막고 안내, 카드의 "말로 고치기" 대신 안내', (t) async {
    var inits = 0;
    voiceFlow.sttInit = () async {
      inits++;
      return true;
    };
    app.quotaLeft.value = 0;
    await pumpPhone(t, const AppShell());
    expect(find.text('오늘 만들기는 다 썼어. 내일 또 만들 수 있어'), findsOneWidget);
    expect(find.text('폭탄 돌리기 하자'), findsNothing, reason: 'AI 예시는 숨김');

    await _tap(t, _stage);
    expect(inits, 0, reason: '듣기를 시작하지 않아야 함');
    expect(voiceFlow.phase, VoicePhase.idle);
    expect(voiceFlow.issue, FlowIssue.quota);
    expect(find.text('오늘 만들기는 다 썼어'), findsOneWidget);
    expect(find.text('내 게임'), findsOneWidget);
    await saveShot('SysHomeQuota');

    // 예시를 눌러도 만들지 않는다
    await t.runAsync(() => voiceFlow.generate('얼음 땡'));
    expect(voiceFlow.phase, VoicePhase.idle);

    final rules = await t.runAsync(loadBuiltInGames);
    voiceFlow.showRule(rules!.firstWhere((r) => r.type == GameType.shakeCount));
    await _settle(t);
    expect(find.text('말로 고치기'), findsNothing);
    expect(find.text('오늘 만들기는 다 썼어.\n내일 또 만들 수 있어'), findsOneWidget);
    await saveShot('SysCardQuota');
    await t.runAsync(() => voiceFlow.startListening(edit: true));
    expect(inits, 0);
    expect(voiceFlow.phase, VoicePhase.card);
    voiceFlow.backHome();
    await close(t);
  });

  testWidgets('마이크 꺼짐: 설정 열기 카드 + 글자로 쓰기', (t) async {
    voiceFlow.sttInit = () async => false;
    await pumpPhone(t, const AppShell());
    await _tap(t, _stage);
    expect(voiceFlow.issue, FlowIssue.mic);
    expect(find.text('마이크가 꺼져 있어'), findsOneWidget);
    expect(find.text('설정에서 마이크 켜기'), findsOneWidget);
    await saveShot('SysMicDenied');

    await _tap(t, find.text('글자로 쓰기'));
    expect(find.text('게임 만들기'), findsOneWidget, reason: '글로 쓰기 창');
    expect(voiceFlow.issue, isNull);
    await close(t);
  });

  testWidgets('게임 중 공이 끊기면 멈추고 덮개 → 가상 공으로 이어서', (t) async {
    await _clearBalls(t);
    await t.runAsync(() => app.balls.addVirtual('A'));
    final rules = await t.runAsync(loadBuiltInGames);
    final rule = rules!.firstWhere((r) => r.type == GameType.shakeCount);
    await pumpPhone(t, PlayScreen(rule: rule), frames: 6);
    final GameRunner runner = debugLastRunner!;
    expect(runner.paused, isFalse);

    await t.runAsync(() => app.balls.remove('A'));
    await _settle(t, 3);
    expect(find.text('공이 끊겼어'), findsOneWidget);
    expect(runner.paused, isTrue);
    final at = runner.clock.elapsed;
    await _settle(t, 10);
    expect(runner.clock.elapsed, at, reason: '멈춘 동안 시계도 멈춤');
    await saveShot('SysPlayLost');

    await _tap(t, find.text('가상 공으로 계속'));
    expect(find.text('다시 이어졌어!'), findsOneWidget);
    expect(runner.links['A'], same(app.balls.link('A')));
    await saveShot('SysPlayBack');

    await t.pump(const Duration(milliseconds: 1500));
    await _settle(t, 3);
    expect(find.text('다시 이어졌어!'), findsNothing);
    expect(find.text('공이 끊겼어'), findsNothing);
    expect(runner.paused, isFalse);

    // 새 가상 공 흔들기도 엔진에 닿는다
    await _settle(t, 30);
    (app.balls.link('A') as VirtualBall).shake();
    await _settle(t, 3);
    expect(t.takeException(), isNull);
    await close(t);
    await _clearBalls(t);
  });
}
