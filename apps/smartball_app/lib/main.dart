import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/app_state.dart';
import 'ui/demo.dart';
import 'ui/onboarding/splash_screen.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/welcome_screen.dart';

export 'services/app_state.dart' show app;

/// `--dart-define=SCREEN=<디자인 파일 이름>`이면 그 화면만 예시 데이터로 연다.
const demoScreen = String.fromEnvironment('SCREEN');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await app.settings.load();
  if (demoScreen.isNotEmpty) {
    app.demo = true;
  } else {
    if (app.settings.virtualBall) await app.balls.addVirtual('A');
    await app.start();
  }
  runApp(const SmartBallApp());
}

class SmartBallApp extends StatelessWidget {
  const SmartBallApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SmartBall Play',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // 소개 · 처음 연결 · 홈 중 어디로 갈지는 시작 화면이 정한다
      home: demoScreen.isNotEmpty
          ? const DemoScreen(name: demoScreen)
          : const SplashScreen(),
      builder: (context, child) {
        openShell = (ctx) => Navigator.of(ctx).pushAndRemoveUntil(
              PageRouteBuilder<void>(
                pageBuilder: (_, __, ___) => const AppShell(),
                transitionsBuilder: (_, a, __, c) =>
                    FadeTransition(opacity: a, child: c),
              ),
              (_) => false,
            );
        // 시스템 글자 크기가 커도 레이아웃이 깨지지 않게 조금만 따른다
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
              textScaler: mq.textScaler.clamp(maxScaleFactor: 1.15)),
          child: child!,
        );
      },
    );
  }
}
