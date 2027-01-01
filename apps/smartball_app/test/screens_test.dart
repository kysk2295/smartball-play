// 모든 화면(디자인 15개 + 이름 정하기 + 누가 놀아?)이 예외·넘침 없이 그려지는지.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartball_app/services/app_state.dart';
import 'package:smartball_app/ui/demo.dart';
import 'package:smartball_app/ui/home/voice_flow.dart';
import 'package:smartball_app/ui/theme.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    app.demo = true;
    voiceFlow
      ..phase = VoicePhase.idle
      ..notice = null;
  });

  for (final name in demoScreens) {
    testWidgets('화면 $name', (tester) async {
      tester.view.physicalSize = const Size(1206, 2622); // iPhone 17 Pro
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: DemoScreen(name: name)));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(find.textContaining('모르는 화면'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
