import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ball/ball_link.dart';
import '../../ball/ball_sfx.dart';
import '../../protocol/command_tracker.dart' show AckResult;
import '../../protocol/messages.dart';
import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../icons.dart';
import '../look.dart' show ColorTile, Led, Surface;
import '../profiles/nickname_screen.dart';
import '../onboarding/ball_name_screen.dart';
import '../profiles/who_plays.dart';
import '../settings/parts.dart' show SetIc;
import '../settings/settings_screen.dart';
import '../system_states.dart' show BatteryGlyph;
import '../theme.dart';
import '../welcome_screen.dart';
import '../widgets.dart';

/// 14 공 탭: 연결 · 공 이름 · 공 빛 바꾸기 · 매트 PDF · 닉네임. 서버·가상 공 같은 어른용은 설정(톱니)에.
class BallTab extends StatefulWidget {
  const BallTab({super.key, this.demoProfiles});
  final List<Profile>? demoProfiles;

  @override
  State<BallTab> createState() => BallTabState();
}

class BallTabState extends State<BallTab> with SingleTickerProviderStateMixin {
  List<Profile> _profiles = const [];

  /// 데모 화면(공 없음)에서 고른 빛. 진짜 공은 [BallLink.light]가 안다.
  LedCommand? _demoLight;

  /// 마지막 빛·진동 명령을 공이 받았는지. 아직 안 보냈거나 기다리는 중이면 null.
  bool? _acked;
  int _sendNo = 0;

  /// 부르르: 공 사진이 잠깐 흔들린다.
  late final AnimationController _shake = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 450));

  static const swatches = <(String, Color, LedCommand)>[
    ('파랑', C.listen, LedCommand(0, 90, 255)),
    ('보라', C.think, LedCommand(140, 60, 255)),
    ('노랑', C.speak, LedCommand(255, 170, 0)),
    ('초록', C.win, LedCommand(0, 255, 110)),
    ('자홍 (사진 판정용)', Color(0xFFFF4FD8), LedCommand(255, 0, 255)),
  ];

  @override
  void initState() {
    super.initState();
    app.balls.addListener(_refresh);
    app.settings.addListener(_refresh);
    reload();
  }

  @override
  void dispose() {
    app.balls.removeListener(_refresh);
    app.settings.removeListener(_refresh);
    _shake.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> reload() async {
    if (widget.demoProfiles != null) {
      setState(() => _profiles = widget.demoProfiles!);
      return;
    }
    final ps = await app.profiles.list().catchError((_) => <Profile>[]);
    if (mounted) setState(() => _profiles = ps);
  }

  Future<void> _send(BallCommand c) async {
    final no = ++_sendNo;
    setState(() => _acked = null);
    final rs = await Future.wait([for (final l in app.balls.connected) l.send(c)]);
    if (!mounted || no != _sendNo || rs.isEmpty) return;
    setState(() => _acked = rs.every((r) => r == AckResult.ok));
  }

  LedCommand? _lightOf(BallLink? l) => l == null ? _demoLight : l.light;

  /// 색 구슬을 누름: 켜져 있는 색을 다시 누르면 끈다.
  void _tapLight(BallLink? l, LedCommand color) {
    final c =
        _lightOf(l)?.body == color.body ? const LedCommand.off() : color;
    unawaited(_send(c));
    setState(() => _demoLight = c);
  }

  void _buzz() {
    unawaited(_send(const VibCommand(400)));
    _shake.forward(from: 0);
  }

  /// 공 스피커 시험. [_voiceNote]에 결과를 보여 준다.
  String? _voiceNote;

  Future<void> _beep(BallLink l) async {
    setState(() => _voiceNote = null);
    final r = await l.send(const BeepCommand(1500, 300));
    if (!mounted) return;
    setState(() => _voiceNote = r == AckResult.ok ? '삐 소리를 보냈어요' : '공이 답하지 않아요');
  }

  void _effect(BallLink l, Sfx s) {
    setState(() => _voiceNote = app.settings.sound ? null : '설정에서 소리를 켜 줘');
    unawaited(app.speech.effect(l, s));
  }

  Future<void> _talk(BallLink l, String text) async {
    if (text.trim().isEmpty) return;
    setState(() => _voiceNote = '공이 말하는 중…');
    final ok = await app.speech.sayOnBall(l, text.trim());
    if (!mounted) return;
    setState(() => _voiceNote = ok ? null : '목소리를 보내지 못했어요');
  }

  Future<void> _typeAndTalk(BallLink l) async {
    final text = await _talkDialog(context);
    if (text != null && mounted) await _talk(l, text);
  }

  Future<void> _openPdf(String mat) async {
    final uri = app.api.matPdf(mat);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF를 열 수 없어요. 설정 → 고급에서 게임 서버 주소를 확인해 줘')));
    }
  }

  Future<void> _connect() async {
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => const WelcomeScreen(addBall: true)));
    _refresh();
  }

  Future<void> _nickname([Profile? p]) async {
    await Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => NicknameScreen(profile: p)));
    await reload();
  }

  Future<void> _settings() async {
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) =>
                SettingsScreen(demoProfiles: widget.demoProfiles)));
    await reload();
  }

  Future<void> _rename(String slot, BallLink? l) async {
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => BallNameScreen(ball: l, slot: slot)));
    _refresh();
  }

  /// 화면에 보일 공 이름 (별명 → "공 A").
  String _label(String slot, BallLink? l) => l != null
      ? app.ballLabel(l)
      : app.settings.ballNameOf(slot: slot) ?? '공 $slot';

  @override
  Widget build(BuildContext context) {
    final demo = app.demo;
    final a = app.balls.link('A');
    final b = app.balls.link('B');
    final aOn = demo || a?.state == LinkState.connected;
    final bOn = b?.state == LinkState.connected;

    return ListView(
      padding: EdgeInsets.fromLTRB(
          18, context.topPad(58), 18, context.bottomPad(110)),
      children: [
        Row(
          children: [
            Expanded(child: Text('공', style: T.d(32))),
            CircleButton(
              icon: SetIc.gear,
              semantics: '설정',
              onTap: _settings,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _ballCard('A', a, aOn),
        const SizedBox(height: 16),
        if (bOn || b?.state == LinkState.connecting)
          _ballCard('B', b, bOn)
        else
          _addCard(aOn),
        const SizedBox(height: 24),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text('매트', style: T.d(21))),
            Text('인쇄해서 바닥에', style: T.b(13, color: C.muted)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _matTile('과녁', C.win, Ic.target, () => _openPdf('target_rings')),
            const SizedBox(width: 10),
            _matTile('빙고', const Color(0xFFFFA94D), Ic.bingo,
                () => _openPdf('grid_3x3')),
            const SizedBox(width: 10),
            _matTile('컬링·골대', const Color(0xFF5AD1E6), Ic.curling, _morePdfs),
          ],
        ),
        const SizedBox(height: 24),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text('누가 놀아요', style: T.d(21))),
            Text('${_profiles.length}/${ProfilesRepo.maxProfiles}',
                style: T.m(12, color: C.muted)),
          ],
        ),
        const SizedBox(height: 4),
        for (final p in _profiles)
          _row(
            '',
            TextLink('바꾸기', size: 14, onTap: () => _nickname(p)),
            leading: Row(
              children: [
                Avatar(p, size: 30),
                const SizedBox(width: 10),
                Text(p.nickname, style: T.b(15)),
              ],
            ),
          ),
        if (_profiles.length < ProfilesRepo.maxProfiles)
          _row('', const SizedBox(),
              last: true,
              leading: GestureDetector(
                onTap: () => _nickname(),
                child: Text('+ 이름 더하기', style: T.b(15, color: C.listen)),
              )),
        const SizedBox(height: 12),
        _moreLink(),
      ],
    );
  }

  Future<void> _morePdfs() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(20, 22, 20, ctx.bottomPad(30)),
        decoration: const BoxDecoration(
          color: C.panel,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('인쇄용 PDF', style: T.d(24)),
            const SizedBox(height: 12),
            GhostButton(label: '색 칸 매트', onTap: () => _openPdf('color_grid')),
            const SizedBox(height: 10),
            GhostButton(label: '골대 매트', onTap: () => _openPdf('goal')),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, Widget trailing,
          {bool last = false, Widget? leading}) =>
      Container(
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
          border:
              last ? null : const Border(bottom: BorderSide(color: C.divider)),
        ),
        child: Row(
          children: [
            Expanded(child: leading ?? Text(label, style: T.b(15))),
            const SizedBox(width: 10),
            trailing,
          ],
        ),
      );

  /// 매트 타일: 색 아이콘 + 이름. 누르면 인쇄 PDF.
  Widget _matTile(String label, Color color, String icon, VoidCallback onTap) =>
      Expanded(
        child: Press(
          onTap: onTap,
          semantics: '$label 매트 인쇄용 PDF',
          child: Surface(
            radius: 18,
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ColorTile(
                    color: color,
                    icon: icon,
                    size: 58,
                    width: double.infinity,
                    radius: 12,
                    iconSize: 30),
                const SizedBox(height: 8),
                Text(label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: T.b(13, weight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      );

  /// 공 B (또는 첫 공) 연결하기: 점선 카드.
  Widget _addCard(bool aOn) => Press(
        onTap: _connect,
        child: DashedBox(
          radius: 24,
          child: Container(
            constraints: const BoxConstraints(minHeight: 74),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                DashedBox(
                  radius: 23,
                  color: C.dim,
                  child: SizedBox(
                    width: 46,
                    height: 46,
                    child: Center(
                      child: Text('+',
                          style: T.b(24, color: C.muted, height: 1.1)),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aOn ? '공 B 연결하기' : '공 연결하기', style: T.d(18)),
                      const SizedBox(height: 2),
                      Text(aOn ? '얼음 땡처럼 공 두 개로 하는 게임용' : '공을 흔들어서 깨우면 찾아요',
                          style: T.b(13, color: C.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  /// 서버 · 펌웨어 · 가상 공은 설정으로 옮겼다. 여기는 짧은 길만.
  Widget _moreLink() => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _settings,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Text('설정에서 더 보기 (서버, 펌웨어, 가상 공)',
                    style: T.b(13, color: C.muted)),
              ),
              Ic(Ic.chevron, size: 16, color: C.muted),
            ],
          ),
        ),
      );

  Widget _ballCard(String slot, BallLink? link, bool on) {
    final demo = app.demo;
    // 데모 화면은 디자인 시안 값(82%)으로 보여 준다.
    final batt = demo ? 82 : link?.status?.battery;
    final power = link?.status?.power;
    final light = _lightOf(link);
    final lit = swatches.indexWhere((s) => s.$3.body == light?.body);
    // 공이 꺼져 있다고 아는 때만 카드 빛도 끈다. 모르면 기본 파랑.
    final dark = !on || (light?.isOff ?? false);
    final tint = lit < 0 ? C.listen : swatches[lit].$2;
    // end가 null이면 화면 전체가 비므로, 끊겼을 때는 아래에서 빛만 끈다.
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: tint),
      duration: const Duration(milliseconds: 400),
      builder: (context, wash, _) => Surface(
        padding: const EdgeInsets.all(18),
        tint: dark ? null : wash,
        tintAt: const Alignment(-0.64, -0.6),
        tintSize: 1.1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AnimatedBuilder(
                  animation: _shake,
                  builder: (context, child) {
                    final t = _shake.value;
                    final k = math.sin(t * math.pi * 4) * (1 - t * 0.3);
                    return Transform.translate(
                      offset: Offset(-7 * k, 0),
                      child: Transform.rotate(
                          angle: -2 * math.pi / 180 * k, child: child),
                    );
                  },
                  child: _BallRing(
                      battery: on ? batt : null,
                      glow: dark ? null : wash,
                      dim: !on),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_label(slot, link),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.d(26, height: 1.15)),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (on)
                            const Led(C.win, size: 7)
                          else
                            const Dot(C.muted, size: 7),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              on
                                  ? '연결됨'
                                  : link?.state == LinkState.connecting
                                      ? '연결하는 중…'
                                      : '연결 안 됨',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.b(13, color: on ? C.win : C.muted),
                            ),
                          ),
                        ],
                      ),
                      if (!on && link?.state == LinkState.connecting) ...[
                        const SizedBox(height: 4),
                        Text('켜져 있으면 저절로 이어져요',
                            style: T.b(13, color: C.muted)),
                      ],
                    ],
                  ),
                ),
                if (!on && link?.state == LinkState.connecting)
                  Pill(
                    text: '그만',
                    bg: C.panel2,
                    onTap: () => unawaited(app.disconnectBall(slot)),
                  )
                else if (!on)
                  Pill(
                    text: '찾기',
                    bg: C.panel2,
                    onTap: _connect,
                  )
                else
                  Align(
                    alignment: Alignment.topRight,
                    child: Pill(
                      text: '이름 바꾸기',
                      fontSize: 12,
                      color: C.soft,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 6),
                      onTap: () => _rename(slot, link),
                    ),
                  ),
              ],
            ),
            if (on && (demo || link?.isVirtual == false)) ...[
              const SizedBox(height: 14),
              _BatteryBox(
                battery: batt,
                power: demo ? BallPower.none : power,
                waiting: !demo && link?.status == null,
                lightOn: light?.isOff == false,
              ),
            ],
            if (on && link?.status?.saving == true) ...[
              const SizedBox(height: 14),
              Text(
                  power == BallPower.charging
                      ? '배터리가 적어서 빛과 소리를 껐어요. 조금 차면 다시 켜져요'
                      : '배터리가 적어서 빛과 소리를 껐어요. 충전해 주세요',
                  style: T.b(13, color: C.speak)),
            ],
            if (on) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                      child: Text(
                          lit < 0 ? '공 빛 바꾸기' : '공 빛 · 다시 누르면 꺼져요',
                          style: T.b(13, color: C.muted))),
                  if (_acked case final ok?)
                    Text(ok ? '공이 받았어요' : '공이 답하지 않아요',
                        style: T.b(13, color: ok ? C.win : C.speak)),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    for (var i = 0; i < swatches.length; i++) ...[
                      _Orb(
                        color: swatches[i].$2,
                        label: lit == i
                            ? '${swatches[i].$1} 끄기'
                            : swatches[i].$1,
                        selected: lit == i,
                        onTap: () => _tapLight(link, swatches[i].$3),
                      ),
                      if (i < swatches.length - 1) const SizedBox(width: 10),
                    ],
                    const Spacer(),
                    Press(
                      onTap: _buzz,
                      semantics: '진동',
                      child: const Pill(
                        text: '부르르',
                        minHeight: 40,
                        padding: EdgeInsets.symmetric(horizontal: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (on && link != null && !link.isVirtual) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                      child: Text('공 소리', style: T.b(13, color: C.muted))),
                  if (_voiceNote case final n? when link.canSpeak)
                    Text(n, style: T.b(13, color: C.soft)),
                ],
              ),
              const SizedBox(height: 10),
              if (!link.canSpeak)
                Text('공 프로그램을 새로 넣으면 소리가 나요',
                    style: T.b(13, color: C.muted))
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (text, onTap) in [
                      ('삐 소리', () => _beep(link)),
                      (
                        '인사하기',
                        () => _talk(link,
                            '안녕! 나는 ${_label(slot, link)}. 오늘은 뭐 하고 놀까?')
                      ),
                      ('따라 말하기', () => _typeAndTalk(link)),
                    ])
                      Pill(
                        text: text,
                        minHeight: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        onTap: onTap,
                      ),
                  ],
                ),
              if (link.canSpeak) ...[
                const SizedBox(height: 16),
                Text('효과음', style: T.b(13, color: C.muted)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in Sfx.values)
                      Pill(
                        text: s.label,
                        minHeight: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        onTap: () => _effect(link, s),
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// 공이 가득 찼을 때 읽히는 %. 펌웨어 4.2.0은 전압을 조금 낮게 재서, 밤새 충전해도
/// 87~89%에서 끝난다 (2026-12-29, 12-30 기록). 펌웨어를 고치면 100으로 되돌린다.
const _fullReading = 88;

/// 이 %부터는 충전이 끝나면 다 찬 것으로 본다.
const _fullFrom = 85;

/// 다 찰 때까지 남은 시간 (어림). 400 mAh를 약 100 mA로 채우고, 끝에서 느려지는
/// 것과 공이 쓰는 전기로 20%를 더 본다. 빛은 충전 전류보다 많이 쓸 수 있어 켜져
/// 있으면 시간을 말하지 않는다.
@visibleForTesting
String chargeLeft(int battery, {required bool lightOn}) {
  if (lightOn) return '빛을 끄면 더 빨리 차요';
  if (battery >= _fullFrom) return '거의 다 찼어요';
  final min = (_fullReading - battery) / _fullReading * 400 / 100 * 1.2 * 60;
  final t = math.max(1, (min / 10).round()) * 10; // 10분 단위
  final h = t ~/ 60, m = t % 60;
  return '다 차려면 약 ${[if (h > 0) '$h시간', if (m > 0) '$m분'].join(' ')}';
}

/// 배터리 %와 충전 상태를 크게 보여 주는 칸. 모르는 것은 모른다고 적는다.
class _BatteryBox extends StatelessWidget {
  const _BatteryBox(
      {required this.battery,
      required this.power,
      required this.waiting,
      required this.lightOn});
  final int? battery;
  final BallPower? power;

  /// 막 연결해서 공이 아직 상태를 안 보냄.
  final bool waiting, lightOn;

  @override
  Widget build(BuildContext context) {
    final b = battery;
    final charging = power == BallPower.charging;
    final full = power == BallPower.idle && (b ?? 0) >= _fullFrom;
    final (String state, Color color) = switch (power) {
      _ when waiting => ('배터리 확인하는 중…', C.muted),
      BallPower.charging => ('충전 중', C.win),
      BallPower.idle when full => ('다 찼어요', C.win),
      BallPower.idle => ('충전이 멈췄어요', C.speak),
      BallPower.none => ('충전 안 하는 중', C.soft),
      null => ('충전 상태를 알 수 없어요', C.muted),
    };
    final String? sub = waiting
        ? null
        : b == null
            ? '배터리 양을 읽지 못했어요'
            : charging
                ? chargeLeft(b, lightOn: lightOn)
                : power == null
                    ? '공 프로그램 4.2부터 보여요'
                    : full && b < 95
                        ? '숫자는 조금 낮게 나올 수 있어요'
                        : null;
    final level = b == null
        ? C.muted
        : b <= 20 && !charging
            ? C.lose
            : C.win;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0x0DFFFFFF),
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: charging ? C.win.withOpacity(0.5) : C.line),
      ),
      child: Row(
        children: [
          BatteryGlyph(b ?? 0, color: level),
          const SizedBox(width: 10),
          Text(b == null ? '--%' : '$b%',
              style: T.d(26, color: b == null ? C.muted : C.text)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (charging)
                      const Icon(Icons.bolt, size: 18, color: C.win),
                    Flexible(
                        child: Text(state, style: T.b(15, color: color))),
                  ],
                ),
                if (sub != null)
                  Text(sub, style: T.b(12.5, color: C.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 공이 할 말을 적는 창.
Future<String?> _talkDialog(BuildContext context) {
  var text = '';
  final side = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: C.line2));
  return showDialog<String>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: C.panel,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: const BorderSide(color: C.line)),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('공이 할 말', style: T.d(22)),
            const SizedBox(height: 14),
            TextField(
              autofocus: true,
              maxLength: 80,
              style: T.b(16),
              cursorColor: C.listen,
              onChanged: (v) => text = v,
              onSubmitted: (v) => Navigator.pop(ctx, v),
              decoration: InputDecoration(
                hintText: '여기에 적으면 공이 말해요',
                hintStyle: T.b(15, color: C.muted),
                filled: true,
                fillColor: C.panel2,
                border: side,
                enabledBorder: side,
              ),
            ),
            const SizedBox(height: 8),
            BigButton(
              label: '말하기',
              color: C.text,
              textColor: C.bg,
              height: 52,
              fontSize: 19,
              onTap: () => Navigator.pop(ctx, text),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 공 사진 + 배터리 링 (초록 호 = 남은 배터리, 모르면 회색 링만).
class _BallRing extends StatelessWidget {
  const _BallRing({this.battery, this.glow, this.dim = false});
  final int? battery;
  final Color? glow;
  final bool dim;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 96,
        height: 96,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: (battery ?? 0).clamp(0, 100) / 100),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => CustomPaint(
                    painter: _RingPainter(battery == null ? null : v)),
              ),
            ),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  if (glow != null)
                    BoxShadow(
                        color: glow!.withOpacity(0.7),
                        blurRadius: 18,
                        spreadRadius: 1),
                ],
              ),
              child: Opacity(
                opacity: dim ? 0.45 : 1,
                child:
                    Image.asset('assets/ball/ball.png', width: 72, height: 72),
              ),
            ),
          ],
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.level);

  /// 0~1, null이면 모름 (회색 링만).
  final double? level;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 4;
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = const Color(0x14FFFFFF));
    final v = level;
    if (v == null || v <= 0) return;
    final color = v <= 0.2 ? C.lose : C.win;
    canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2,
        2 * math.pi * v,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.level != level;
}

/// 빛나는 구슬 (흰 → 색). 고르면 테와 빛무리.
class _Orb extends StatelessWidget {
  const _Orb(
      {required this.color,
      required this.label,
      required this.selected,
      required this.onTap});
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        semantics: label,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutBack,
              width: selected ? 38 : 34,
              height: selected ? 38 : 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: const Alignment(-0.3, -0.4),
                  radius: 0.9,
                  colors: [Colors.white, color],
                  stops: const [0, 0.55],
                ),
                boxShadow: selected
                    ? [
                        // 바깥 빛 → 색 테 → 안쪽 어두운 틈 (나중 것이 위)
                        BoxShadow(
                            color: color.withOpacity(0.8),
                            blurRadius: 18,
                            spreadRadius: 5),
                        BoxShadow(color: color, spreadRadius: 5),
                        const BoxShadow(color: C.s1, spreadRadius: 3),
                      ]
                    : [
                        BoxShadow(
                            color: color.withOpacity(0.25), blurRadius: 10),
                      ],
              ),
            ),
          ),
        ),
      );
}
