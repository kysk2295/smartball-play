// 시작 화면 · 소개 3장 · 권한 안내: 그려지고, 버튼이 맞는 화면으로 보내는지.
//   SHOTS=1 flutter test test/onboarding_launch_test.dart --update-goldens

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/onboarding/intro_screen.dart';
import 'package:smartball_app/ui/onboarding/permission_screen.dart';
import 'package:smartball_app/ui/onboarding/splash_screen.dart';
import 'package:smartball_app/ui/shell.dart';
import 'package:smartball_app/ui/welcome_screen.dart';

import 'shot_helper.dart';

const _stt = MethodChannel('plugin.csdcorp.com/speech_to_text');

/// 시간을 흘린다 (그림 파일 읽기도 끝나게).
Future<void> _run(WidgetTester t, int frames) async {
  for (var i = 0; i < frames; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// 그림을 미리 읽고 한 번 더 그린다 (캡처에 그림이 빠지지 않게).
Future<void> _images(WidgetTester t) async {
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await t.pump();
}

Future<void> _clear(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    app.demo = true;
    app.settings
      ..introDone = false
      ..welcomeDone = false;
  });

  testWidgets('시작 화면: 움직임과 캡처', (t) async {
    await loadShotFonts();
    await pumpPhone(t, const SplashScreen(), frames: 0);
    await _images(t);
    await saveShot('Splash0'); // 실행 화면과 같은 첫 모습
    await t.pump(const Duration(milliseconds: 450));
    await _images(t);
    await saveShot('SplashMid');
    await t.pump(const Duration(milliseconds: 900));
    await _images(t);
    await saveShot('SplashEnd');
    expect(find.text('SmartBall'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(IntroScreen), findsOneWidget);
    await _clear(t);
  });

  for (final (intro, welcome, want) in [
    (false, false, IntroScreen),
    (true, false, WelcomeScreen),
    (true, true, AppShell),
  ]) {
    testWidgets('시작 화면 → $want (소개 $intro, 연결 $welcome)', (t) async {
      app.settings
        ..introDone = intro
        ..welcomeDone = welcome;
      await pumpPhone(t, const SplashScreen(), frames: 0);
      await t.pump(const Duration(milliseconds: 1600));
      await t.pump(const Duration(milliseconds: 600));
      await _run(t, 3);
      expect(find.byType(SplashScreen), findsNothing);
      expect(find.byType(want), findsOneWidget);
      expect(t.takeException(), isNull);
      await _clear(t);
    });
  }

  testWidgets('시작 화면: 움직임 줄이기면 짧게', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpPhone(t, const SplashScreen(), frames: 0);
    expect(find.text('말하면 게임이 되는 공'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 800));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(IntroScreen), findsOneWidget);
    await _clear(t);
  });

  testWidgets('소개 3장 → 권한 안내', (t) async {
    await loadShotFonts();
    await pumpPhone(t, const IntroScreen(), frames: 16);
    expect(find.text('공이 친구가 돼요'), findsOneWidget);
    await saveShot('Intro1');

    await t.tap(find.text('다음'));
    await _run(t, 20);
    await _images(t);
    expect(find.text('말하면 게임이 생겨요'), findsOneWidget);
    await saveShot('Intro2');

    await t.tap(find.text('다음'));
    await _run(t, 22);
    await _images(t);
    expect(find.text('매트와 카메라로 더 재밌게'), findsOneWidget);
    expect(find.text('시작하기'), findsOneWidget);
    await saveShot('Intro3');

    await t.tap(find.text('시작하기'));
    await _run(t, 6);
    expect(app.settings.introDone, isTrue);
    expect(find.byType(PermissionScreen), findsOneWidget);
    await saveShot('Permission');
    expect(t.takeException(), isNull);
    await _clear(t);
  });

  testWidgets('소개: 건너뛰기 → 권한 안내', (t) async {
    await pumpPhone(t, const IntroScreen(), frames: 3);
    await t.tap(find.text('건너뛰기'));
    await _run(t, 6);
    expect(app.settings.introDone, isTrue);
    expect(find.byType(PermissionScreen), findsOneWidget);
    await _clear(t);
  });

  testWidgets('권한: 나중에 할게 → 처음 연결', (t) async {
    await pumpPhone(t, const PermissionScreen(), frames: 3);
    expect(find.text('블루투스'), findsOneWidget);
    expect(find.text('허용하고 계속하기'), findsOneWidget);
    await t.tap(find.text('나중에 할게'));
    await _run(t, 6);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    await _clear(t);
  });

  testWidgets('권한: 거절하면 안내만 보이고 계속 갈 수 있다', (t) async {
    await loadShotFonts();
    app.demo = false;
    addTearDown(() => app.demo = true);
    final calls = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_stt, (c) async {
      calls.add(c.method);
      return false; // 권한 없음 / 거절
    });
    addTearDown(() =>
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_stt, null));
    await pumpPhone(t, const PermissionScreen(), frames: 3);
    await t.tap(find.text('허용하고 계속하기'));
    app.demo = true;
    await _run(t, 4);
    expect(calls, contains('initialize'));
    expect(find.text('꺼짐'), findsOneWidget);
    expect(find.textContaining('설정 > SmartBall'), findsOneWidget);
    await saveShot('PermissionDenied');
    await t.tap(find.text('계속하기'));
    await _run(t, 6);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    await _clear(t);
  });

  testWidgets('권한: 허용하면 바로 처음 연결', (t) async {
    app.demo = false;
    addTearDown(() => app.demo = true);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_stt,
        (c) async => c.method == 'initialize');
    addTearDown(() =>
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_stt, null));
    await pumpPhone(t, const PermissionScreen(), frames: 3);
    await t.tap(find.text('허용하고 계속하기'));
    // 누른 뒤에는 데모로 돌린다: 다음 화면(처음 연결)이 진짜 공을 찾지 않게
    app.demo = true;
    await _run(t, 6);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    await _clear(t);
  });
}
