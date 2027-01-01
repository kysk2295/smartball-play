// 처음 설정: 공 연결 → 공 이름 → 내 이름 → 준비 끝. 화면 상태마다 그려 보고(SHOTS=1이면 사진),
// 이름 저장 · 건너뛰기 · 닉네임 검사 · 화면 순서를 손가락으로 따라가 본다.
//   SHOTS=1 flutter test test/onboarding_setup_test.dart --update-goldens

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/services/repos.dart';
import 'package:smartball_app/ui/onboarding/ball_name_screen.dart';
import 'package:smartball_app/ui/onboarding/ready_screen.dart';
import 'package:smartball_app/ui/profiles/nickname_screen.dart';
import 'package:smartball_app/ui/welcome_screen.dart';

import 'shot_helper.dart';

Future<void> _settle(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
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

Future<void> _type(WidgetTester t, String s) async {
  await t.enterText(find.byType(TextField), s);
  await _settle(t, 3);
}

/// 화면을 내리고 남은 타이머를 정리한다.
Future<void> _close(WidgetTester t) async {
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
}

void main() {
  var shells = 0;
  late LocalProfilesRepo profiles;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.demo = true;
    await app.settings.load();
    app.settings.ballNames = {};
    app.settings.welcomeDone = false;
    app.settings.virtualBall = false;
    profiles = LocalProfilesRepo(MemoryStore());
    app.profiles = profiles;
    shells = 0;
    openShell = (_) => shells++;
  });

  tearDown(() async {
    for (final s in const ['A', 'B']) {
      await app.balls.remove(s);
    }
  });

  group('화면', () {
    setUp(loadShotFonts);

    for (final (name, phase) in [
      ('Welcome_searching', null),
      ('Welcome_slow', WelcomePhase.slow),
      ('Welcome_btOff', WelcomePhase.btOff),
      ('Welcome_denied', WelcomePhase.denied),
      ('Welcome_connecting', WelcomePhase.connecting),
      ('Welcome_failed', WelcomePhase.failed),
      ('Welcome_connected', WelcomePhase.connected),
    ]) {
      testWidgets(name, (t) async {
        await pumpPhone(t, WelcomeScreen(debugPhase: phase));
        await saveShot(name);
        await _close(t);
      });
    }

    testWidgets('Welcome_addBall', (t) async {
      await pumpPhone(t, const WelcomeScreen(addBall: true));
      expect(find.text('나중에 할게'), findsOneWidget);
      await saveShot('Welcome_addBall');
      await _close(t);
    });

    testWidgets('BallName_first', (t) async {
      await pumpPhone(t, const BallNameScreen(first: true));
      expect(find.text('공 이름을 지어 줘!'), findsOneWidget);
      expect(find.text('나중에 지을게'), findsOneWidget);
      await saveShot('BallName_first');
      await _close(t);
    });

    testWidgets('BallName_edit', (t) async {
      await app.settings.setBallName(slot: 'A', name: '반짝이');
      await pumpPhone(t, const BallNameScreen());
      expect(find.text('공 이름 바꾸기'), findsOneWidget);
      expect(find.text('나중에 지을게'), findsNothing);
      expect(find.text('안녕, 나는 반짝이야!'), findsOneWidget);
      await saveShot('BallName_edit');
      await _close(t);
    });

    testWidgets('BallName_keyboard', (t) async {
      await pumpPhone(t, const BallNameScreen(first: true));
      await t.showKeyboard(find.byType(TextField));
      t.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
      await _type(t, '통통');
      await _settle(t, 4);
      expect(find.text('안녕, 나는 통통이야!'), findsOneWidget);
      // 키보드가 올라와도 버튼이 보인다
      final btn = t.getRect(find.text('이 이름으로 할래'));
      expect(btn.bottom, lessThan(844 - 336));
      await saveShot('BallName_keyboard');
      await _close(t);
    });

    testWidgets('Nickname_first', (t) async {
      await pumpPhone(t, const NicknameScreen(first: true));
      expect(find.text('너는 누구야?'), findsOneWidget);
      await saveShot('Nickname_first');
      await _close(t);
    });

    testWidgets('Nickname_two_kids', (t) async {
      await pumpPhone(t, const NicknameScreen(first: true));
      await _type(t, '하늘');
      await _tap(t, find.text('한 명 더 넣기'));
      await _type(t, '도윤');
      await _tap(t, find.text('한 명 더 넣기'));
      await _type(t, '서');
      expect(find.text('같이 놀 친구 2명'), findsOneWidget);
      await saveShot('Nickname_two_kids');
      await _close(t);
    });

    testWidgets('Nickname_error', (t) async {
      await profiles.add('하늘', 0);
      await pumpPhone(t, const NicknameScreen());
      await _type(t, '하늘');
      expect(find.text('이미 있는 이름이에요'), findsOneWidget);
      await saveShot('Nickname_error');
      await _close(t);
    });

    testWidgets('Nickname_edit', (t) async {
      final p = await profiles.add('하늘', 3);
      await pumpPhone(t, NicknameScreen(profile: p));
      expect(find.text('이름 바꾸기'), findsOneWidget);
      expect(find.text('지우기'), findsOneWidget);
      expect(find.text('한 명 더 넣기'), findsNothing);
      await saveShot('Nickname_edit');
      await _close(t);
    });

    testWidgets('Ready', (t) async {
      await pumpPhone(
          t,
          const ReadyScreen(ballName: '콩이', kids: [
            Profile('1', '하늘', 0),
            Profile('2', '도윤', 1),
          ]),
          frames: 8);
      expect(find.text('준비 끝!'), findsOneWidget);
      expect(find.text('하늘, 도윤이랑 콩이, 놀 준비 됐어!'), findsOneWidget);
      await saveShot('Ready');
      await _close(t);
    });
  });

  group('공 이름', () {
    testWidgets('추천 이름을 누르면 칸이 채워지고 저장된다', (t) async {
      var done = 0;
      await pumpPhone(t, BallNameScreen(first: true, onDone: () => done++),
          frames: 4);
      await _tap(t, find.text('데굴이'));
      expect(find.text('안녕, 나는 데굴이야!'), findsOneWidget);
      await _tap(t, find.text('이 이름으로 할래'));
      await _settle(t, 14);
      expect(app.settings.ballNames['slot:A'], '데굴이');
      expect(done, 1);
      await _close(t);
    });

    testWidgets('빈 이름은 안 되고, 건너뛰면 저장하지 않는다', (t) async {
      var done = 0;
      await pumpPhone(
          t, BallNameScreen(slot: 'B', first: true, onDone: () => done++),
          frames: 4);
      await _tap(t, find.text('이 이름으로 할래'));
      expect(find.text('공 이름을 써 줘'), findsOneWidget);
      expect(done, 0);
      await _type(t, '   ');
      await _tap(t, find.text('이 이름으로 할래'));
      expect(find.text('공 이름을 써 줘'), findsOneWidget);
      await _tap(t, find.text('나중에 지을게'));
      expect(done, 1);
      expect(app.settings.ballNames, isEmpty);
      await _close(t);
    });

    testWidgets('8글자를 넘게 쓸 수 없다', (t) async {
      await pumpPhone(t, const BallNameScreen(slot: 'B'), frames: 4);
      await _type(t, '가나다라마바사아자차');
      final tf = t.widget<TextField>(find.byType(TextField));
      expect(tf.controller!.text.characters.length,
          lessThanOrEqualTo(BallNameScreen.maxLength));
      await _close(t);
    });
  });

  group('닉네임', () {
    testWidgets('검사: 빈 칸 · 너무 김 · 같은 이름', (t) async {
      await pumpPhone(t, const NicknameScreen(first: true), frames: 4);
      await _tap(t, find.text('이 이름으로 할래'));
      expect(find.text('이름을 써 줘'), findsOneWidget);
      await _type(t, '가나다라마바사아자차카');
      expect(find.text('${ProfilesRepo.maxLength}글자까지 돼요'), findsOneWidget);
      await _type(t, '하늘');
      await _tap(t, find.text('한 명 더 넣기'));
      expect((await profiles.list()).map((p) => p.nickname), ['하늘']);
      await _type(t, '하늘');
      expect(find.text('이미 있는 이름이에요'), findsOneWidget);
      await _tap(t, find.text('이 이름으로 할래'));
      expect((await profiles.list()).length, 1);
      await _close(t);
    });

    testWidgets('여러 명 넣고 빼고, 다 됐어로 끝낸다', (t) async {
      var done = 0;
      await pumpPhone(t, NicknameScreen(first: true, onDone: () => done++),
          frames: 4);
      await _type(t, '하늘');
      await _tap(t, find.text('한 명 더 넣기'));
      await _type(t, '도윤');
      await _tap(t, find.text('한 명 더 넣기'));
      expect(find.text('같이 놀 친구 2명'), findsOneWidget);
      // 새 사람은 아직 안 쓴 색으로
      final two = await profiles.list();
      expect(two[0].color, isNot(two[1].color));
      await _tap(t, find.bySemanticsLabel('도윤 빼기'));
      expect(find.text('같이 놀 친구 1명'), findsOneWidget);
      expect((await profiles.list()).map((p) => p.nickname), ['하늘']);
      await _tap(t, find.text('다 됐어!'));
      expect(done, 1);
      await _close(t);
    });

    testWidgets('바꾸기는 그대로 동작한다', (t) async {
      final p = await profiles.add('하늘', 0);
      await pumpPhone(t, NicknameScreen(profile: p), frames: 4);
      await _type(t, '하늘이');
      await _tap(t, find.text('바꾸기'));
      expect((await profiles.list()).single.nickname, '하늘이');
      await _close(t);
    });
  });

  group('순서', () {
    testWidgets('가상 공: 공 이름은 건너뛰고 내 이름 → 준비 끝 → 홈', (t) async {
      await pumpPhone(t, const WelcomeScreen(), frames: 4);
      await _tap(t, find.text('공 없이 가상 공으로 해 보기'));
      expect(find.byType(BallNameScreen), findsNothing);
      expect(find.text('너는 누구야?'), findsOneWidget);
      expect(app.settings.virtualBall, isTrue);
      expect(app.balls.hasVirtual, isTrue);
      await _type(t, '하늘');
      await _tap(t, find.text('이 이름으로 할래'));
      expect(find.byType(ReadyScreen), findsOneWidget);
      expect(find.text('하늘, 놀 준비 됐어!'), findsOneWidget);
      expect(shells, 0);
      await _tap(t, find.text('놀러 가기'));
      expect(shells, 1);
      expect(app.settings.welcomeDone, isTrue);
      await _close(t);
    });

    testWidgets('공 찾음: 공 이름 → 내 이름 → 준비 끝', (t) async {
      await pumpPhone(
          t, const WelcomeScreen(debugPhase: WelcomePhase.connected),
          frames: 4);
      await _tap(t, find.text('좋아, 다음!'));
      expect(find.text('공 이름을 지어 줘!'), findsOneWidget);
      await _tap(t, find.text('콩이'));
      await _tap(t, find.text('이 이름으로 할래'));
      await _settle(t, 14);
      expect(app.settings.ballNames['slot:A'], '콩이');
      expect(find.text('너는 누구야?'), findsOneWidget);
      await _type(t, '하늘');
      await _tap(t, find.text('이 이름으로 할래'));
      expect(find.text('하늘이랑 콩이, 놀 준비 됐어!'), findsOneWidget);
      await _close(t);
    });

    testWidgets('이름이 이미 있으면 내 이름 화면을 건너뛴다', (t) async {
      await profiles.add('하늘', 0);
      await pumpPhone(
          t, const WelcomeScreen(debugPhase: WelcomePhase.connected),
          frames: 4);
      await _tap(t, find.text('좋아, 다음!'));
      await _tap(t, find.text('나중에 지을게'));
      expect(find.byType(NicknameScreen), findsNothing);
      expect(find.byType(ReadyScreen), findsOneWidget);
      expect(app.settings.ballNames, isEmpty);
      await _close(t);
    });

    testWidgets('공 하나 더: 이름 짓고 공 탭으로 돌아간다', (t) async {
      await pumpPhone(
          t,
          Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.push(
                      ctx,
                      MaterialPageRoute<void>(
                          builder: (_) => const WelcomeScreen(
                              addBall: true,
                              debugPhase: WelcomePhase.connected))),
                  child: const Text('공 탭'),
                ),
              ),
            ),
          ),
          frames: 2);
      await _tap(t, find.text('공 탭'));
      await _tap(t, find.text('좋아, 다음!'));
      await _tap(t, find.text('별이'));
      await _tap(t, find.text('이 이름으로 할래'));
      await _settle(t, 14);
      expect(app.settings.ballNames['slot:B'], '별이');
      expect(find.text('공 탭'), findsOneWidget);
      expect(find.byType(BallNameScreen), findsNothing);
      await _close(t);
    });
  });
}
