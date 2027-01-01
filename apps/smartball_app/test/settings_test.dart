// 설정 · 처음부터 다시 하기 · 도움말 · 약관 화면.
//   화면 사진: SHOTS=1 flutter test test/settings_test.dart --update-goldens

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/services/app_services.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/demo.dart' show demoProfiles;
import 'package:smartball_app/ui/onboarding/splash_screen.dart';
import 'package:smartball_app/ui/settings/help_screen.dart';
import 'package:smartball_app/ui/settings/legal_screen.dart';
import 'package:smartball_app/ui/settings/parts.dart';
import 'package:smartball_app/ui/settings/reset_screen.dart';
import 'package:smartball_app/ui/settings/settings_screen.dart';
import 'package:smartball_app/ui/shell.dart';
import 'package:smartball_app/ui/widgets.dart';

import 'shot_helper.dart';

Future<void> _settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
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

/// 끝까지 내리기.
Future<void> _toBottom(WidgetTester t) async {
  final s = t.state<SettingsScreenState>(find.byType(SettingsScreen));
  s.scroll.jumpTo(s.scroll.position.maxScrollExtent);
  await _settle(t, 4);
}

Future<void> _clear(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
  await t.runAsync(() async {
    for (final l in [...app.balls.connected]) {
      await app.balls.remove(l.slot);
    }
  });
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.demo = true;
    await app.settings.clearAll();
  });

  test('기존 운영 서버 주소는 새 기본 주소로 전환된다', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
        'server_url', 'https://old-smartball.example.com/');

    final settings = Settings();
    await settings.load();

    expect(settings.serverUrl, Settings.defaultServerUrl);
  });

  test('사용자가 지정한 서버 주소를 유지한다', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('server_url', 'http://192.168.1.10:8000');

    final settings = Settings();
    await settings.load();

    expect(settings.serverUrl, 'http://192.168.1.10:8000');
  });

  group('화면', () {
    setUp(() async {
      await app.balls.addVirtual('A');
      await app.settings.setBallName(slot: 'A', name: '콩이');
      await loadShotFonts();
    });

    testWidgets('설정 위 · 아래', (t) async {
      await pumpPhone(t, const SettingsScreen(demoProfiles: demoProfiles));
      expect(find.text('우리 집 아이들'), findsOneWidget);
      expect(find.text('콩이'), findsOneWidget);
      await saveShot('Settings');
      await _toBottom(t);
      expect(find.text('처음부터 다시 하기'), findsOneWidget);
      await saveShot('SettingsBottom');
      await _clear(t);
    });

    testWidgets('설정 고급 펼침', (t) async {
      await pumpPhone(t,
          const SettingsScreen(demoProfiles: demoProfiles, openAdvanced: true));
      await _toBottom(t);
      expect(find.text('게임 서버'), findsOneWidget);
      expect(find.text('기기 ID'), findsOneWidget);
      await saveShot('SettingsAdvanced');
      await _clear(t);
    });

    testWidgets('처음부터 다시 하기 · 누르는 중', (t) async {
      await pumpPhone(t, const ResetScreen(profiles: demoProfiles, gameCount: 2));
      expect(find.text('닉네임 4명'), findsOneWidget);
      await saveShot('Reset');
      await t.pumpWidget(const SizedBox());
      await pumpPhone(t,
          const ResetScreen(profiles: demoProfiles, gameCount: 2, holdAt: 0.55));
      await saveShot('ResetHold');
      await _clear(t);
    });

    testWidgets('도움말 · 약관', (t) async {
      await pumpPhone(t, const HelpScreen(open: 0));
      await saveShot('Help');
      await t.pumpWidget(const SizedBox());
      await pumpPhone(t, const LegalScreen(kind: LegalKind.privacy));
      expect(find.text('초안 · 출시 전 검토 필요'), findsOneWidget);
      await saveShot('Legal');
      await t.pumpWidget(const SizedBox());
      await pumpPhone(t, const LegalScreen(kind: LegalKind.terms));
      await saveShot('Terms');
      await _clear(t);
    });

    testWidgets('공 탭 (톱니 · 공 이름)', (t) async {
      await pumpPhone(
          t, const AppShell(initialTab: 3, demoProfiles: demoProfiles));
      expect(find.text('콩이'), findsOneWidget);
      expect(find.text('이름 바꾸기'), findsOneWidget);
      await saveShot('BallTab');
      await _clear(t);
    });
  });

  group('동작', () {
    Future<void> open(WidgetTester t, Widget home) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      t.view.padding = const FakeViewPadding(top: 141, bottom: 102);
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: home));
      await _settle(t);
    }

    testWidgets('소리 · 진동 켜고 끄기가 저장된다', (t) async {
      await open(t, const SettingsScreen(demoProfiles: demoProfiles));
      expect(app.settings.sound, isTrue);
      await _tap(t, find.text('소리'));
      expect(app.settings.sound, isFalse);
      await _tap(t, find.byType(SetSwitch).at(1));
      expect(app.settings.ballVoice, isFalse);
      await _tap(t, find.byType(SetSwitch).at(2));
      expect(app.settings.haptics, isFalse);
      final p = await t.runAsync(SharedPreferences.getInstance);
      expect(p!.getBool('sound_on'), isFalse);
      expect(p.getBool('ball_voice_on'), isFalse);
      expect(p.getBool('haptic_on'), isFalse);
      await _tap(t, find.text('진동'));
      expect(app.settings.haptics, isTrue);
      await _clear(t);
    });

    testWidgets('고급은 접혀 있다가 펼쳐진다', (t) async {
      await open(t, const SettingsScreen(demoProfiles: demoProfiles));
      expect(find.text('게임 서버'), findsNothing);
      await _toBottom(t);
      await _tap(t, find.text('고급 설정'));
      expect(find.text('게임 서버'), findsOneWidget);
      expect(find.text('가상 공'), findsOneWidget);
      await _clear(t);
    });

    testWidgets('도움말 질문을 누르면 펼쳐진다', (t) async {
      await open(t, const HelpScreen());
      // 긴 글은 낱말 이음(U+2060)이 들어 있어서 빼고 찾는다
      final step = find.byWidgetPredicate((w) =>
          w is Text && (w.data ?? '').replaceAll('\u2060', '').contains('A4 종이에'));
      expect(step, findsNothing);
      await _tap(t, find.text('매트는 어디서 받아요?'));
      expect(step, findsOneWidget);
      await _tap(t, find.text('매트는 어디서 받아요?'));
      expect(step, findsNothing);
      await _clear(t);
    });

    testWidgets('공 탭 톱니 → 설정', (t) async {
      await open(t, const AppShell(initialTab: 3, demoProfiles: demoProfiles));
      await _tap(t,
          find.byWidgetPredicate((w) => w is CircleButton && w.icon == SetIc.gear));
      expect(find.text('우리 집 아이들'), findsOneWidget);
      expect(find.text('도윤'), findsOneWidget);
      await _clear(t);
    });

    testWidgets('꾹 눌러야 지우고, 다 지우면 처음 화면으로', (t) async {
      await t.runAsync(() async {
        await app.settings.setWelcomeDone();
        await app.settings.setBallName(slot: 'A', name: '콩이');
      });
      final oldId = app.settings.deviceId;
      await open(t, const ResetScreen(profiles: demoProfiles, gameCount: 2));
      final btn = find.byKey(const ValueKey('reset-hold'));

      // 짧게 누르면 아무 일도 없다
      await t.tap(btn);
      await _settle(t, 4);
      expect(app.settings.welcomeDone, isTrue);

      // 0.7초 누르다 놓아도 없다
      var g = await t.startGesture(t.getCenter(btn));
      await t.pump(const Duration(milliseconds: 700));
      await g.up();
      await _settle(t, 6);
      expect(app.settings.welcomeDone, isTrue);
      expect(find.text('다 지웠어요'), findsOneWidget); // 겹쳐 있지만 투명
      expect(
          t.widget<AnimatedOpacity>(find.ancestor(
              of: find.text('다 지웠어요'),
              matching: find.byType(AnimatedOpacity))).opacity,
          0);

      // 1.5초 넘게 누르면 지운다
      g = await t.startGesture(t.getCenter(btn));
      for (var i = 0; i < 17; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await _settle(t, 4);
      await g.up();
      expect(app.settings.welcomeDone, isFalse);
      expect(app.settings.ballNames, isEmpty);
      expect(app.settings.deviceId, isNot(oldId));
      expect(
          t.widget<AnimatedOpacity>(find.ancestor(
              of: find.text('다 지웠어요'),
              matching: find.byType(AnimatedOpacity))).opacity,
          1);

      await _settle(t, 20);
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(ResetScreen), findsNothing);
      await _clear(t);
    });
  });
}
