// 실제 세상 상태: 인터넷 없음 · 게임 서버 없음 · 공 끊김 · 배터리 부족 · 마이크 꺼짐 · 오늘 만들기 끝.
// 홈과 플레이 화면이 같이 쓰는 띠·카드·덮개.

import 'package:flutter/material.dart';

import '../services/api_client.dart' show hasInternet;
import '../services/app_state.dart';
import 'ball_stage.dart';
import 'icons.dart';
import 'look.dart';
import 'theme.dart';
import 'widgets.dart';

/// 화면 확인용 (테스트·스크린샷): 데모 모드라도 실제 공 상태를 보여 준다.
class SysDebug {
  static bool realBalls = false;
}

/// 게임 서버에 닿는지. 홈 띠가 본다.
class NetWatch {
  static final down = ValueNotifier<bool>(false);
  static final busy = ValueNotifier<bool>(false);

  /// 인터넷은 되는데 게임 서버만 안 될 때 true ([down]일 때만 뜻이 있다).
  static final serverOnly = ValueNotifier<bool>(false);

  /// 띠를 닫으면 다음 실패 때까지 숨긴다.
  static final dismissed = ValueNotifier<bool>(false);

  /// 홈 띠가 보일 때.
  static bool get showBanner => down.value && !dismissed.value;
  static Listenable get changes => 
      Listenable.merge([down, dismissed, busy, serverOnly]);

  /// `/v1/me` 다시 물어보기 (테스트에서 바꿔 끼운다).
  static Future<Object?> Function() refresh = () => app.refreshMe();

  /// 인터넷 자체가 되는지 (테스트에서 바꿔 끼운다).
  static Future<bool> Function() internet = hasInternet;
  static int _turn = 0;

  static Future<bool> check() async {
    if (busy.value) return !down.value;
    busy.value = true;
    try {
      final ok = await refresh() != null;
      ok ? markUp() : await markDown();
      return ok;
    } catch (_) {
      await markDown();
      return false;
    } finally {
      busy.value = false;
    }
  }

  /// 서버에 못 닿음: 인터넷 탓인지 서버 탓인지 알아본 뒤에 알린다 (길어야 3초).
  static Future<void> markDown() async {
    final turn = ++_turn;
    final online = await internet();
    if (turn != _turn) return; // 그사이 다시 닿았거나 새로 확인하는 중
    serverOnly.value = online;
    if (!down.value) dismissed.value = false;
    down.value = true;
  }

  static void markUp() {
    _turn++;
    down.value = false;
  }

  static void dismiss() => dismissed.value = true;

  /// 테스트 사이 초기화.
  static void reset() {
    down.value = false;
    busy.value = false;
    dismissed.value = false;
    serverOnly.value = false;
    _turn++;
    refresh = () => app.refreshMe();
    internet = hasInternet;
  }
}

/// 디자인 파일에 없는 아이콘 몇 개 (같은 24 격자·선 굵기).
class SysIc {
  static const _h =
      '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="2" stroke-linecap="round" stroke-linejoin="round">';
  static const wifiOff = '$_h<path d="M2 8.8a15 15 0 0 1 4.2-2.6M9.7 5.2'
      'A15 15 0 0 1 22 8.8M5 12.6a10 10 0 0 1 5.1-2.5M16.6 11A10 10 0 0 1 19 12.6'
      'M8.5 16.1a5 5 0 0 1 7 0M12 20h.01M3 3l18 18"/></svg>';
  static const serverOff = '$_h<path d="M5.8 5.8A7 7 0 0 0 9 19h8.5'
      'a4.5 4.5 0 0 0 1.3-.2M21.5 16.5a4.5 4.5 0 0 0-4-6.5h-1.8A7 7 0 0 0 10 5.1'
      'M3 3l18 18"/></svg>';
  static const micOff =
      '$_h<path d="M15 9.3V6a3 3 0 0 0-5.7-1.3M9 9v2a3 3 0 0 0 '
      '5.1 2.1M5 11a7 7 0 0 0 11.6 5.3M19 11a7 7 0 0 1-.5 2.6M12 18v3M3 3l18 18"/></svg>';
  static const moon =
      '$_h<path d="M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z"/>'
      '</svg>';
}

/// 홈 위쪽 작은 띠: 노란 점 + 안내 + "다시 해 보기" + 닫기.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner(
      {super.key,
      required this.onRetry,
      required this.onClose,
      this.busy = false,
      this.serverOnly = false});
  final VoidCallback onRetry, onClose;
  final bool busy;

  /// 인터넷은 되는데 게임 서버만 안 될 때.
  final bool serverOnly;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        liveRegion: true,
        child: Surface(
          radius: 18,
          tint: C.speak,
          tintSize: 0.5,
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: Row(
            children: [
              const Led(C.speak),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    serverOnly
                        ? '게임 서버가 쉬고 있어서\n기본 게임만 할 수 있어'
                        : '인터넷이 안 돼서\n기본 게임만 할 수 있어',
                    style: T.b(13.5, height: 1.35, weight: FontWeight.w500)),
              ),
              const SizedBox(width: 6),
              Press(
                onTap: busy ? null : onRetry,
                semantics: '다시 해 보기',
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: C.speak.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: C.speak.withOpacity(0.35)),
                  ),
                  child: Text(busy ? '확인 중…' : '다시 해 보기',
                      style: T.b(12.5,
                          color: const Color(0xFFFFE3A0),
                          weight: FontWeight.w500)),
                ),
              ),
              CircleButton(
                icon: Ic.close,
                size: 34,
                iconSize: 14,
                bg: Colors.transparent,
                border: null,
                fg: C.muted,
                onTap: onClose,
                semantics: '닫기',
              ),
            ],
          ),
        ),
      );
}

/// 안내 카드: 색 아이콘 + 제목 + 설명 + 버튼 두 개 (큰 것 · 테두리).
class IssueCard extends StatelessWidget {
  const IssueCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    required this.primary,
    required this.onPrimary,
    this.secondary,
    this.onSecondary,
    this.onClose,
  });
  final String icon, title, body, primary;
  final Color color;
  final VoidCallback onPrimary;
  final String? secondary;
  final VoidCallback? onSecondary;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        liveRegion: true,
        child: Surface(
          tint: color,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ColorTile(color: color, icon: icon, size: 44, iconSize: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: T.d(21, height: 1.2)),
                        const SizedBox(height: 3),
                        Text(body,
                            style: T.b(13.5, color: C.soft, height: 1.45)),
                      ],
                    ),
                  ),
                  if (onClose != null)
                    Transform.translate(
                      offset: const Offset(6, -6),
                      child: CircleButton(
                        icon: Ic.close,
                        size: 32,
                        iconSize: 13,
                        bg: Colors.transparent,
                        border: null,
                        fg: C.muted,
                        onTap: onClose,
                        semantics: '닫기',
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: BigButton(
                      label: primary,
                      color: color,
                      height: 48,
                      fontSize: 17,
                      onTap: onPrimary,
                    ),
                  ),
                  if (secondary != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: GhostButton(
                          label: secondary!, height: 48, onTap: onSecondary),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
}

/// 위에서 내려오는 알림 (배터리 등). 몇 초 뒤 저절로 사라진다.
class BatteryToast extends StatelessWidget {
  const BatteryToast(
      {super.key,
      required this.name,
      required this.battery,
      required this.onClose});
  final String name;
  final int battery;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        liveRegion: true,
        child: Surface(
          radius: 20,
          tint: C.lose,
          tintSize: 0.6,
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              BatteryGlyph(battery),
              const SizedBox(width: 12),
              Expanded(
                child: Text('$name 배터리가 얼마 안 남았어.\n충전 받침대에 올려 줘',
                    style: T.b(13.5, height: 1.4, weight: FontWeight.w500)),
              ),
              Text('$battery%', style: T.m(13, color: C.lose)),
              CircleButton(
                icon: Ic.close,
                size: 34,
                iconSize: 14,
                bg: Colors.transparent,
                border: null,
                fg: C.muted,
                onTap: onClose,
                semantics: '닫기',
              ),
            ],
          ),
        ),
      );
}

/// 작은 건전지 그림 (남은 만큼 채움).
class BatteryGlyph extends StatelessWidget {
  const BatteryGlyph(this.level, {super.key, this.color = C.lose});
  final int level;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 17,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: color, width: 1.8),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: (level / 100).clamp(0.12, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: [
                    BoxShadow(color: color.withOpacity(0.6), blurRadius: 6)
                  ],
                ),
              ),
            ),
          ),
          Container(
            width: 2.5,
            height: 7,
            margin: const EdgeInsets.only(left: 1.5),
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(1)),
          ),
        ],
      );
}

/// 흐린 회색 공 (끊김·연결 안 됨).
class DimBall extends StatelessWidget {
  const DimBall({super.key, required this.child, this.opacity = 0.4});
  final Widget child;
  final double opacity;

  static const _grey = ColorFilter.matrix([
    0.33, 0.33, 0.33, 0, 0, //
    0.33, 0.33, 0.33, 0, 0, //
    0.33, 0.33, 0.33, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) => Opacity(
      opacity: opacity, child: ColorFiltered(colorFilter: _grey, child: child));
}

/// 게임 중 공이 끊겼을 때 화면 전체를 덮는다. 다시 이어지면 초록으로 "다시 이어졌어!".
class BallLostOverlay extends StatelessWidget {
  const BallLostOverlay({
    super.key,
    required this.names,
    required this.back,
    required this.searching,
    required this.onReconnect,
    required this.onVirtual,
    required this.onQuit,
  });

  /// 끊긴 공 이름 (예: "콩이").
  final List<String> names;
  final bool back, searching;
  final VoidCallback onReconnect, onVirtual, onQuit;

  @override
  Widget build(BuildContext context) {
    final who = names.join(', ');
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.25),
            radius: 0.9,
            colors: [
              Color.alphaBlend(
                  (back ? C.win : C.listen).withOpacity(0.10), C.bg),
              C.bg,
            ],
          ),
        ),
        padding: EdgeInsets.fromLTRB(
            24, context.topPad(64), 24, context.bottomPad(40)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: back
                  ? Pill(
                      text: '게임을 이어서 할게',
                      dot: C.win,
                      color: const Color(0xFFC4F5DE),
                      bg: C.win.withOpacity(0.12),
                      border: C.win.withOpacity(0.35),
                    )
                  : Pill(
                      text: searching ? '공을 다시 찾는 중…' : '게임을 잠깐 멈췄어',
                      dot: searching ? C.listen : C.speak,
                      color: searching
                          ? const Color(0xFFBFE3FF)
                          : const Color(0xFFFFE3A0),
                      bg: (searching ? C.listen : C.speak).withOpacity(0.12),
                      border:
                          (searching ? C.listen : C.speak).withOpacity(0.35),
                    ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: back
                        ? const BallStage(
                            key: ValueKey('back'),
                            mood: BallMood.win,
                            size: 200,
                            decor: false,
                            glow: C.win)
                        : const DimBall(
                            key: ValueKey('lost'),
                            child: BallStage(
                                mood: BallMood.still, size: 200, decor: false),
                          ),
                  ),
                  const SizedBox(height: 26),
                  Text(back ? '다시 이어졌어!' : '공이 끊겼어',
                      textAlign: TextAlign.center,
                      style: T.d(36, height: 1.15)),
                  const SizedBox(height: 10),
                  Text(
                    back
                        ? '$who 준비 완료. 하던 데부터 다시 하자'
                        : '$who 연결이 끊어졌어.\n공을 가까이 두고 한 번 흔들어 줘',
                    textAlign: TextAlign.center,
                    style: T.b(15, color: C.muted, height: 1.5),
                  ),
                ],
              ),
            ),
            // 버튼 자리를 비워 둬서 공이 제자리에 있게
            if (back) const SizedBox(height: 152),
            if (!back) ...[
              BigButton(
                label: '다시 연결',
                icon: Ic.bluetooth,
                color: C.listen,
                textColor: const Color(0xFF06121F),
                height: 56,
                fontSize: 20,
                onTap: onReconnect,
              ),
              const SizedBox(height: 10),
              GhostButton(label: '가상 공으로 계속', onTap: onVirtual),
              const SizedBox(height: 4),
              Center(
                  child: TextLink('그만하기',
                      color: C.muted, size: 15, onTap: onQuit)),
            ],
          ],
        ),
      ),
    );
  }
}
