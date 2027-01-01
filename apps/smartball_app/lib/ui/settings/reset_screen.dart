import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../icons.dart';
import '../look.dart' show Halo, Surface;
import '../onboarding/splash_screen.dart';
import '../theme.dart';
import 'parts.dart';

/// 처음부터 다시 하기 ("로그아웃" 자리). 무엇이 지워지는지 보여 주고,
/// 빨간 버튼을 1.5초 꾹 눌러야 지운다 (아이가 실수로 누르지 않게).
class ResetScreen extends StatefulWidget {
  const ResetScreen({super.key, this.profiles, this.gameCount, this.holdAt});

  /// 지울 닉네임 (없으면 여기서 읽는다).
  final List<Profile>? profiles;

  /// 내가 만든 게임 수 (없으면 여기서 읽는다).
  final int? gameCount;

  /// 화면 확인용: 버튼을 이만큼(0~1) 누르고 있는 모습으로 연다.
  final double? holdAt;

  static const hold = Duration(milliseconds: 1500);

  @override
  State<ResetScreen> createState() => _ResetScreenState();
}

class _ResetScreenState extends State<ResetScreen>
    with SingleTickerProviderStateMixin {
  late List<Profile>? _profiles = widget.profiles;
  late int? _games = widget.gameCount;
  bool _working = false, _done = false;

  late final AnimationController _hold =
      AnimationController(vsync: this, duration: ResetScreen.hold)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _reset();
        });

  @override
  void initState() {
    super.initState();
    if (widget.holdAt != null) _hold.value = widget.holdAt!;
    _load();
  }

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (app.demo) return;
    if (_profiles == null) {
      final ps = await app.profiles.list().catchError((_) => <Profile>[]);
      if (mounted) setState(() => _profiles = ps);
    }
    if (_games == null) {
      final gs = await app.games.mine().then((g) => g.length).catchError((_) => -1);
      if (mounted && gs >= 0) setState(() => _games = gs);
    }
  }

  void _down() {
    if (_working) return;
    if (app.settings.haptics) HapticFeedback.lightImpact();
    _hold.forward();
  }

  void _up() {
    if (_working || _hold.isCompleted) return;
    _hold.animateBack(0,
        duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
  }

  Future<void> _reset() async {
    if (_working) return;
    setState(() => _working = true);
    if (app.settings.haptics) unawaited(HapticFeedback.heavyImpact());
    await app.resetAll();
    if (!mounted) return;
    setState(() => _done = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (!mounted) return;
    unawaited(Navigator.of(context).pushAndRemoveUntil(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 500),
          pageBuilder: (_, __, ___) => const SplashScreen(),
          transitionsBuilder: (_, a, __, child) =>
              FadeTransition(opacity: a, child: child),
        ),
        (_) => false));
  }

  @override
  Widget build(BuildContext context) {
    final ps = _profiles;
    final names = ps == null || ps.isEmpty
        ? null
        : ps.map((p) => p.nickname).join(', ');
    final ballNames = app.settings.ballNames.values.toList();
    final id = app.settings.deviceId;
    final shortId = id.length > 8 ? id.substring(0, 8) : id;

    final page = SetPage(
      title: '처음부터 다시 하기',
      bottom: _HoldBar(
        hold: _hold,
        working: _working,
        onDown: _down,
        onUp: _up,
        onConfirm: _reset,
      ),
      children: [
        Center(
          child: SizedBox(
            width: 120,
            height: 92,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Halo(C.lose.withOpacity(0.22), size: 150),
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: C.lose.withOpacity(0.12),
                    border: Border.all(color: C.lose.withOpacity(0.45)),
                  ),
                  alignment: Alignment.center,
                  child: Ic(Ic.redo, size: 28, color: C.lose),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text('이 폰을 처음 상태로 돌려요',
            textAlign: TextAlign.center, style: T.d(25)),
        const SizedBox(height: 8),
        Text('로그인이 없어서 모든 게 이 폰에 묶여 있어요.\n지우면 앱을 처음 깐 날처럼 돼요.',
            textAlign: TextAlign.center,
            style: T.b(14, color: C.muted, height: 1.55)),
        const SizedBox(height: 22),
        _label('지워지는 것'),
        Surface(
          radius: 22,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              _item(
                  ps == null ? '닉네임 전부' : '닉네임 ${ps.length}명',
                  names),
              _item(_games == null ? '내가 만든 게임 전부' : '내가 만든 게임 $_games개',
                  '말로 만든 게임이 모두 사라져요'),
              _item('게임 기록', '최고 기록과 지난 게임 모두'),
              _item('공 이름',
                  ballNames.isEmpty ? '공은 다시 연결하면 돼요' : ballNames.join(', ')),
              _item('설정', '소리 · 진동 · 게임 서버 주소', last: true),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _label('그대로인 것'),
        Surface(
          radius: 22,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              _item('공은 멀쩡해요', '다시 흔들어서 깨우면 또 연결돼요', keep: true),
              _item('기본 게임 10개', '흔들기 챌린지, 폭탄 돌리기 같은 게임은 그대로', keep: true,
                  last: true),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: '지운 건 되돌릴 수 없어요. ',
                  style: T.b(12.5, color: C.soft, weight: FontWeight.w600)),
              TextSpan(
                  text: keepWords('새 기기 ID가 생겨서 서버에 남은 예전 기록과도 이어지지 않아요.'
                      '${shortId.isEmpty ? '' : ' 서버 기록까지 지우고 싶으면 지우기 전에 기기 ID($shortId…)를 적어 문의해 주세요.'}'),
                  style: T.b(12.5, color: C.muted)),
            ]),
            style: const TextStyle(height: 1.55),
          ),
        ),
      ],
    );

    return Stack(
      children: [
        page,
        // 다 지웠어요: 잠깐 보여 주고 처음 화면으로
        IgnorePointer(
          ignoring: !_done,
          child: AnimatedOpacity(
            opacity: _done ? 1 : 0,
            duration: const Duration(milliseconds: 300),
            child: _Done(show: _done),
          ),
        ),
      ],
    );
  }

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
        child: Text(s, style: T.b(13, color: C.muted, weight: FontWeight.w600)),
      );

  Widget _item(String title, String? sub, {bool keep = false, bool last = false}) {
    final c = keep ? C.win : C.lose;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: C.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.withOpacity(0.14),
            ),
            alignment: Alignment.center,
            child: Ic(keep ? Ic.check : SetIc.x, size: 12, color: c),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: T.b(15, weight: FontWeight.w500, height: 1.35)),
                if (sub != null)
                  Text(sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.b(12.5, color: C.muted, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 아래 고정: 꾹 누르면 왼쪽부터 빨갛게 차오르는 버튼.
class _HoldBar extends StatelessWidget {
  const _HoldBar({
    required this.hold,
    required this.working,
    required this.onDown,
    required this.onUp,
    required this.onConfirm,
  });
  final AnimationController hold;
  final bool working;
  final VoidCallback onDown, onUp, onConfirm;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(18, 14, 18, context.bottomPad(30)),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x000D0F15), C.bg],
            stops: [0, 0.35],
          ),
        ),
        child: AnimatedBuilder(
          animation: hold,
          builder: (context, _) {
            final v = hold.value;
            final holding = hold.status == AnimationStatus.forward || v > 0;
            final label = working
                ? '지우는 중...'
                : holding
                    ? '계속 누르고 있어요...'
                    : '꾹 눌러서 모두 지우기';
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  button: true,
                  label: '1.5초 동안 꾹 눌러서 모두 지우기',
                  onLongPress: working ? null : onConfirm,
                  child: Listener(
                    key: const ValueKey('reset-hold'),
                    onPointerDown: (_) => onDown(),
                    onPointerUp: (_) => onUp(),
                    onPointerCancel: (_) => onUp(),
                    child: AnimatedScale(
                      scale: holding && !working ? 0.98 : 1,
                      duration: const Duration(milliseconds: 120),
                      child: Container(
                        height: 62,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(31),
                          color: C.lose.withOpacity(0.10),
                          border: Border.all(color: C.lose.withOpacity(0.55)),
                          boxShadow: [
                            BoxShadow(
                                color: C.lose.withOpacity(0.10 + 0.25 * v),
                                blurRadius: 18 + 14 * v),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(31),
                          child: LayoutBuilder(
                            builder: (context, c) => Stack(
                              fit: StackFit.expand,
                              children: [
                                Center(
                                    child: Text(label,
                                        style: T.d(21, color: C.lose))),
                                // 차오르는 빨강 (그 위 글자는 어둡게)
                                Positioned(
                                  left: 0,
                                  top: 0,
                                  bottom: 0,
                                  width: c.maxWidth * v,
                                  child: ClipRect(
                                    child: OverflowBox(
                                      alignment: Alignment.centerLeft,
                                      minWidth: c.maxWidth,
                                      maxWidth: c.maxWidth,
                                      child: DecoratedBox(
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(colors: [
                                            Color(0xFFE5484D),
                                            C.lose,
                                          ]),
                                        ),
                                        child: Center(
                                            child: Text(label,
                                                style:
                                                    T.d(21, color: C.bg))),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text('실수로 지우지 않게 1.5초 동안 누르고 있어야 해요',
                    textAlign: TextAlign.center,
                    style: T.b(12.5, color: C.faint)),
              ],
            );
          },
        ),
      );
}

/// "다 지웠어요" 잠깐.
class _Done extends StatelessWidget {
  const _Done({required this.show});
  final bool show;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: C.bg.withOpacity(0.96),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: show ? 1 : 0.6,
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutBack,
                child: SizedBox(
                  width: 160,
                  height: 160,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Halo(C.win.withOpacity(0.25), size: 200),
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: C.win.withOpacity(0.14),
                          border: Border.all(color: C.win, width: 2),
                        ),
                        alignment: Alignment.center,
                        child: Ic(Ic.check, size: 38, color: C.win),
                      ),
                    ],
                  ),
                ),
              ),
              Text('다 지웠어요', style: T.d(30)),
              const SizedBox(height: 8),
              Text('처음 화면으로 갈게요', style: T.b(14, color: C.muted)),
            ],
          ),
        ),
      );
}
