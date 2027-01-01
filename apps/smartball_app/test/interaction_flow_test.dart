// 실제 앱 껍데기를 손가락으로 따라가 보기: 탭 이동, 게임 거르기, 게임 고르기 → 가상 공으로
// 시작 → 흔들기 → 결과 → 홈, 기록 탭 이름 바꾸기, 공 탭 빛·부르르·설정 고급.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/ball/virtual_ball.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/demo.dart' show DemoScreen;
import 'package:smartball_app/ui/home/voice_flow.dart';
import 'package:smartball_app/ui/shell.dart';
import 'package:smartball_app/ui/theme.dart';

Future<void> _settle(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  expect(f, findsWidgets, reason: '$f 이 화면에 있어야 함');
  await t.ensureVisible(f.first);
  await t.pump();
  await t.tap(f.first, warnIfMissed: false);
  await _settle(t);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    app.demo = true;
    voiceFlow
      ..phase = VoicePhase.idle
      ..notice = null;
  });

  Future<void> open(WidgetTester t, {Widget? home}) async {
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    t.view.padding = const FakeViewPadding(top: 162, bottom: 102);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: home ?? const AppShell()));
    await _settle(t);
  }

  testWidgets('게임 탭 → 거르기 → 게임 카드 → 가상 공으로 흔들기 → 결과 → 홈', (t) async {
    await open(t);
    expect(find.text('공을 눌러서 말해 봐!'), findsOneWidget);

    await _tap(t, find.text('게임'));
    expect(find.text('흔들기 챌린지'), findsWidgets);

    await _tap(t, find.text('공만으로'));
    expect(find.text('타깃 굴리기'), findsNothing);
    await _tap(t, find.text('매트로'));
    expect(find.text('타깃 굴리기'), findsWidgets);
    expect(find.text('흔들기 챌린지'), findsNothing);
    await _tap(t, find.text('전체'));

    await _tap(t, find.text('흔들기 챌린지'));
    expect(find.text('시작!'), findsOneWidget, reason: '게임 카드가 열려야 함');

    await _tap(t, find.text('시작!'));
    await _tap(t, find.text('가상 공으로 해 보기'));
    expect(app.balls.connected, isNotEmpty);

    // 준비 → 시작! → 흔들기 5번 (목표에 닿으면 바로 끝)
    await _tap(t, find.text('시작!'));
    final ball = app.balls.connected.first as VirtualBall;
    for (var i = 0; i < 5; i++) {
      ball.shake();
      await _settle(t, 2);
    }
    await _settle(t, 30);
    expect(find.text('한 번 더!'), findsOneWidget, reason: '결과 화면');

    await _tap(t, find.text('홈으로'));
    expect(find.text('공을 눌러서 말해 봐!'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    // 가상 공 끊기는 진짜 시간에서 (가짜 시계에서는 끝나지 않는다)
    await t.runAsync(() async {
      for (final l in [...app.balls.connected]) {
        await app.balls.remove(l.slot);
      }
    });
  });

  testWidgets('기록 탭 이름 바꾸기, 공 탭 빛·부르르·설정 고급', (t) async {
    await open(t, home: const DemoScreen(name: 'Records'));
    expect(find.text('기록'), findsWidgets);
    await _tap(t, find.text('도윤'));
    expect(find.text('도윤'), findsWidgets);
    expect(t.takeException(), isNull);

    await _tap(t, find.text('공'));
    expect(find.text('공 빛 바꾸기'), findsOneWidget);
    await _tap(t, find.text('부르르'));
    expect(t.takeException(), isNull);
    // 서버 · 가상 공은 설정 → 고급으로 옮겼다
    await _tap(t, find.textContaining('설정에서 더 보기'));
    await t.scrollUntilVisible(find.text('고급 설정'), 300);
    expect(find.text('게임 서버'), findsNothing, reason: '접혀 있어야 함');
    await _tap(t, find.text('고급 설정'));
    expect(find.text('게임 서버'), findsOneWidget, reason: '펼쳐져야 함');
    await _tap(t, find.bySemanticsLabel('뒤로'));

    await _tap(t, find.text('홈'));
    expect(find.text('공을 눌러서 말해 봐!'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
