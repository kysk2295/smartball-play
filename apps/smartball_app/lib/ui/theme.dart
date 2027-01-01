import 'package:flutter/material.dart';

/// 디자인 토큰 (docs/design/app_v2).
class C {
  static const bg = Color(0xFF0D0F15);
  static const panel = Color(0xFF161922);
  static const panel2 = Color(0xFF171B25);
  static const line = Color(0xFF262C39);
  static const line2 = Color(0xFF272D3A);
  static const line3 = Color(0xFF2F3545);
  static const divider = Color(0xFF1E2330);
  static const text = Color(0xFFEEF0F5);
  static const muted = Color(0xFFA2AABB);
  static const soft = Color(0xFFC9CFDB);
  static const dim = Color(0xFF3A4152);
  static const off = Color(0xFF2A3040);

  // 다듬기 v2.1 재질
  static const top = Color(0xFF131A2B); // 화면 위쪽 빛
  static const s1 = Color(0xFF151924); // 카드 아래
  static const s2 = Color(0xFF1B2030); // 카드 위
  static const faint = Color(0xFF5F677A);
  static const glass = Color(0x0AFFFFFF); // 흰색 4%

  static const listen = Color(0xFF4FB3FF);
  static const think = Color(0xFFB48CFF);
  static const speak = Color(0xFFFFCF4D);
  static const win = Color(0xFF4FE0A0);
  static const lose = Color(0xFFFF6B6B);
  static const playerA = Color(0xFF4F9DFF);
  static const playerB = Color(0xFFFF9A3D);
  static const bomb = Color(0xFFFF7A3C);
  static const magenta = Color(0xFFFF00FF);

  static const players = [
    playerA,
    playerB,
    Color(0xFF4FE0A0),
    Color(0xFFB48CFF)
  ];

  /// 닉네임 색 6개.
  static const profile = [
    playerA,
    playerB,
    win,
    think,
    speak,
    Color(0xFFFF7FA8)
  ];
  static Color profileColor(int i) => profile[i % profile.length];
}

/// 글꼴. Jua = 제목, PlexKR = 본문, PlexMono = 숫자.
class T {
  static const display = 'Jua';
  static const body = 'PlexKR';
  static const mono = 'PlexMono';

  static TextStyle d(double size, {Color color = C.text, double? height}) =>
      TextStyle(
          fontFamily: display,
          fontSize: size,
          color: color,
          height: height,
          fontWeight: FontWeight.w400);

  static TextStyle b(double size,
          {Color color = C.text,
          FontWeight weight = FontWeight.w400,
          double? height}) =>
      TextStyle(
          fontFamily: body,
          fontSize: size,
          color: color,
          fontWeight: weight,
          height: height);

  static TextStyle m(double size, {Color color = C.text, double? height}) =>
      TextStyle(
          fontFamily: mono,
          fontSize: size,
          color: color,
          height: height,
          fontWeight: FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()]);
}

ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: C.bg,
    fontFamily: T.body,
    colorScheme: const ColorScheme.dark(
      surface: C.bg,
      primary: C.listen,
      secondary: C.speak,
      error: C.lose,
      onSurface: C.text,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
  return base.copyWith(
    textTheme: base.textTheme
        .apply(fontFamily: T.body, bodyColor: C.text, displayColor: C.text),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: C.panel2,
      contentTextStyle: T.b(14),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: C.line2)),
    ),
  );
}

/// 디자인은 390×844(위 안전 영역 47, 아래 34) 기준. 실제 기기의 안전 영역에 맞춘다.
extension DesignInsets on BuildContext {
  double topPad(double design) =>
      design - 47 + MediaQuery.paddingOf(this).top.clamp(20.0, 80.0);
  double bottomPad(double design) {
    final b = MediaQuery.paddingOf(this).bottom;
    return (design - 34 + (b == 0 ? 20 : b)).clamp(design * 0.5, design + 20);
  }
}

/// 숫자는 IBM Plex Mono, 한글은 본문 글꼴로 섞어 쓴다 (Mono에는 한글이 없다).
TextSpan monoMix(String s, double size, {Color color = C.text}) {
  final spans = <TextSpan>[];
  for (final m in RegExp(r'[0-9.,:/+\-%~ ]+|[^0-9.,:/+\-%~ ]+').allMatches(s)) {
    final t = m.group(0)!;
    final digits = RegExp(r'[0-9]').hasMatch(t);
    spans.add(TextSpan(
        text: t,
        style: digits ? T.m(size, color: color) : T.b(size, color: color)));
  }
  return TextSpan(children: spans);
}
