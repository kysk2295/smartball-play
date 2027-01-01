import 'dart:async';

import 'package:flutter/material.dart';

import '../launch.dart';
import '../../protocol/messages.dart' show BallPower;
import '../../services/app_state.dart';
import '../look.dart';
import '../system_states.dart';
import '../talk/talk_screen.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home_views.dart';
import 'voice_flow.dart';

Alignment cssAt(double xPct, double yPct) =>
    Alignment(xPct / 50 - 1, yPct / 50 - 1);

/// 홈 무대. 대기일 때만 아래 탭이 보인다 (껍데기가 [VoiceFlow.phase]를 본다).
class HomeTab extends StatefulWidget {
  const HomeTab({super.key, required this.flow, required this.goTab});
  final VoiceFlow flow;
  final ValueChanged<int> goTab;

  /// 이번 실행에서 배터리 알림을 이미 띄운 공 (공마다 한 번).
  static final warnedBattery = <String>{};

  /// 배터리가 이만큼 이하면 알린다.
  static const lowBattery = 20;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  VoiceFlow get flow => widget.flow;
  ValueChanged<int> get goTab => widget.goTab;

  /// 지금 떠 있는 배터리 알림 (공 이름, 남은 %).
  (String, int)? _battery;
  Timer? _batteryTimer;

  @override
  void initState() {
    super.initState();
    app.balls.addListener(_checkBattery);
    _checkBattery();
    // 서버에 닿는지 한 번 물어본다 (데모는 네트워크 없음)
    if (!app.demo) unawaited(NetWatch.check());
  }

  @override
  void dispose() {
    app.balls.removeListener(_checkBattery);
    _batteryTimer?.cancel();
    super.dispose();
  }

  void _checkBattery() {
    for (final l in app.balls.connected) {
      final bat = l.status?.battery;
      // 가상 공은 -1
      if (bat == null || bat < 0 || bat > HomeTab.lowBattery) continue;
      if (l.status?.power == BallPower.charging) continue; // 이미 충전 중
      final key = l.chipId ?? l.slot;
      if (!HomeTab.warnedBattery.add(key)) continue;
      _batteryTimer?.cancel();
      _batteryTimer = Timer(const Duration(seconds: 7), _hideBattery);
      if (mounted) setState(() => _battery = (app.ballLabel(l), bat));
      return;
    }
  }

  /// 공이랑 이야기. 게임을 하자고 하면 그 말로 바로 만든다.
  Future<void> _talk() async {
    unawaited(app.speech.stop());
    final game = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const TalkScreen()));
    if (game != null) await flow.generate(game);
  }

  void _hideBattery() {
    _batteryTimer?.cancel();
    if (mounted) setState(() => _battery = null);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable:
          Listenable.merge([flow, app.balls, app.quotaLeft, NetWatch.changes]),
      builder: (context, _) {
        final (Color color, Alignment at, double rx, double ry, double stop) =
            switch (flow.phase) {
          VoicePhase.idle => (C.top, cssAt(50, 26), 1.2, 0.6, 0.68),
          VoicePhase.listening => (
              const Color(0xFF0F2A48),
              cssAt(50, 38),
              1.1,
              0.6,
              0.72
            ),
          VoicePhase.thinking => (
              const Color(0xFF2A1A4A),
              cssAt(50, 38),
              1.1,
              0.6,
              0.72
            ),
          // 게임 카드: 화면 위쪽이 게임 색으로 물든다
          VoicePhase.card => (
              Color.alphaBlend(
                  (flow.rule == null ? C.speak : gameColor(flow.rule!.type))
                      .withOpacity(0.24),
                  C.bg),
              cssAt(50, 0),
              1.2,
              0.55,
              0.62
            ),
        };
        final Widget view = switch (flow.phase) {
          VoicePhase.idle => MainView(
              flow: flow,
              onBallTab: () => goTab(3),
              onGamesTab: () => goTab(1),
              onType: () => showTypeSheet(context, flow),
              onTalk: _talk,
            ),
          VoicePhase.listening => ListenView(flow: flow),
          VoicePhase.thinking => ThinkView(flow: flow),
          VoicePhase.card => CardView(
              flow: flow,
              onStart: () =>
                  launchGame(context, flow.rule!, savedId: flow.savedId),
              onGames: () {
                flow.backHome();
                goTab(1);
              },
            ),
        };
        return StageBackground(
          color: color,
          center: at,
          rx: rx,
          ry: ry,
          stop: stop,
          edge: flow.phase == VoicePhase.listening ? C.listen : null,
          edgeWidth: 3,
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeOut,
                  child: KeyedSubtree(key: ValueKey(flow.phase), child: view),
                ),
              ),
              // 배터리 알림: 위에서 내려온다
              Positioned(
                left: 16,
                right: 16,
                top: context.topPad(58) + 52,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position:
                          Tween(begin: const Offset(0, -0.4), end: Offset.zero)
                              .animate(a),
                      child: child,
                    ),
                  ),
                  child: _battery == null
                      ? const SizedBox.shrink()
                      : BatteryToast(
                          key: ValueKey(_battery),
                          name: _battery!.$1,
                          battery: _battery!.$2,
                          onClose: _hideBattery,
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 글로 쓰기 (두 번 못 알아들었을 때도).
Future<void> showTypeSheet(BuildContext context, VoiceFlow flow) async {
  final text = await askText(context,
      title: '어떤 놀이 하고 싶어?',
      hint: '예) 폭탄 돌리기인데 더 빨리 터지게',
      button: '게임 만들기');
  if (text != null) {
    flow.misses = 0;
    await flow.generate(text);
  }
}

/// 아래에서 올라오는 글쓰기 칸. 그냥 닫거나 비워 두면 null.
Future<String?> askText(BuildContext context,
    {required String title,
    required String hint,
    required String button}) async {
  final text = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _TypeSheet(title, hint, button),
  );
  final t = text?.trim() ?? '';
  return t.isEmpty ? null : t;
}

class _TypeSheet extends StatefulWidget {
  const _TypeSheet(this.title, this.hint, this.button);
  final String title, hint, button;
  @override
  State<_TypeSheet> createState() => _TypeSheetState();
}

class _TypeSheetState extends State<_TypeSheet> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(
            20, 18, 20, 20 + MediaQuery.paddingOf(context).bottom / 2),
        decoration: const BoxDecoration(
          color: C.panel,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: C.line)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: T.d(22)),
            const SizedBox(height: 12),
            TextField(
              controller: _c,
              autofocus: true,
              minLines: 1,
              maxLines: 3,
              style: T.b(17),
              cursorColor: C.listen,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) => Navigator.pop(context, v),
              decoration: InputDecoration(
                hintText: widget.hint,
                hintStyle: T.b(16, color: C.muted),
                filled: true,
                fillColor: C.panel2,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: C.line2)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: C.line2)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: C.listen)),
              ),
            ),
            const SizedBox(height: 14),
            BigButton(
              label: widget.button,
              color: C.listen,
              textColor: const Color(0xFF06121F),
              height: 56,
              fontSize: 20,
              onTap: () => Navigator.pop(context, _c.text),
            ),
          ],
        ),
      ),
    );
  }
}
