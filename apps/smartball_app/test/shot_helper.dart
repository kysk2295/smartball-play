// 화면 캡처 도우미: SHOTS=1 일 때만 test/shots/<이름>.png 로 저장한다.
//   SHOTS=1 flutter test test/<파일>.dart --update-goldens [--plain-name 이름]

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartball_app/ui/theme.dart';

final shotsOn = Platform.environment['SHOTS'] == '1';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(rootBundle.load('assets/fonts/$f'));
  }
  await l.load();
}

bool _fonts = false;

/// 실제 글꼴 읽기 (한 번만).
Future<void> loadShotFonts() async {
  if (_fonts) return;
  _fonts = true;
  await _font('Jua', ['Jua-Regular.ttf']);
  await _font('PlexKR', [
    'IBMPlexSansKR-Regular.ttf',
    'IBMPlexSansKR-Medium.ttf',
    'IBMPlexSansKR-Bold.ttf'
  ]);
  await _font('PlexMono', ['IBMPlexMono-Medium.ttf']);
}

/// 아이폰 크기(390×844, 위 47 · 아래 34 안전 영역)로 [child]를 띄우고 시간을 흘린다.
Future<void> pumpPhone(WidgetTester t, Widget child, {int frames = 30}) async {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  t.view.padding = const FakeViewPadding(top: 141, bottom: 102);
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: child)));
  for (var i = 0; i < frames; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await t.pump(const Duration(milliseconds: 100));
}

/// 지금 화면을 test/shots/<name>.png 로 (SHOTS=1 일 때만).
Future<void> saveShot(String name) async {
  if (!shotsOn) return;
  await expectLater(
      find.byKey(const ValueKey('shot')), matchesGoldenFile('shots/$name.png'));
}
