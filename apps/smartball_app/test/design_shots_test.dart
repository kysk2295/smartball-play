// 화면 캡처 (디자인 확인용). 평소 테스트에서는 건너뛴다.
//   SHOTS=1 flutter test test/design_shots_test.dart --update-goldens [--plain-name Main]
// → test/shots/<이름>.png (390×844, 3배)

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/demo.dart';
import 'package:smartball_app/ui/home/voice_flow.dart';
import 'package:smartball_app/ui/theme.dart';

final _on = Platform.environment['SHOTS'] == '1';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(rootBundle.load('assets/fonts/$f'));
  }
  await l.load();
}

void main() {
  setUpAll(() async {
    if (!_on) return;
    await _font('Jua', ['Jua-Regular.ttf']);
    await _font('PlexKR', [
      'IBMPlexSansKR-Regular.ttf',
      'IBMPlexSansKR-Medium.ttf',
      'IBMPlexSansKR-Bold.ttf'
    ]);
    await _font('PlexMono', ['IBMPlexMono-Medium.ttf']);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    app.demo = true;
    voiceFlow
      ..phase = VoicePhase.idle
      ..notice = null;
  });

  for (final name in demoScreens) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 141, bottom: 102);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildTheme(),
              home: DemoScreen(name: name))));
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          final img = e.widget as Image;
          await precacheImage(img.image, e);
        }
      });
      await tester.pump(const Duration(milliseconds: 100));
      await expectLater(find.byKey(const ValueKey('shot')),
          matchesGoldenFile('shots/$name.png'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }, skip: !_on);
  }
}
