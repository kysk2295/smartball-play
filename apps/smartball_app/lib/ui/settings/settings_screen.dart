import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ball/ball_link.dart';
import '../../protocol/messages.dart' show BallPower;
import '../../services/app_services.dart' show Settings, Speech;
import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../icons.dart';
import '../look.dart' show Avatar, Led;
import '../onboarding/ball_name_screen.dart';
import '../profiles/nickname_screen.dart';
import '../theme.dart';
import '../welcome_screen.dart';
import '../widgets.dart';
import 'help_screen.dart';
import 'legal_screen.dart';
import 'parts.dart';
import 'reset_screen.dart';

/// 설정: 아이들 이름 · 공 · 소리와 진동 · 도움말 · 앱 정보 · 고급 · 처음부터 다시 하기.
/// 로그인이 없어서 "로그아웃" 대신 "처음부터 다시 하기"가 맨 아래에 있다.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.demoProfiles, this.openAdvanced = false});

  /// 화면 확인용 닉네임 (있으면 서버에 묻지 않는다).
  final List<Profile>? demoProfiles;

  /// 고급을 펼친 채로 연다 (화면 확인용).
  final bool openAdvanced;

  @override
  State<SettingsScreen> createState() => SettingsScreenState();
}

class SettingsScreenState extends State<SettingsScreen> {
  List<Profile> _profiles = const [];
  bool? _serverOk;
  String? _voice; // 공이 쓰는 목소리
  late bool _advanced = widget.openAdvanced;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    app.balls.addListener(_refresh);
    app.settings.addListener(_refresh);
    _reload();
  }

  @override
  void dispose() {
    app.balls.removeListener(_refresh);
    app.settings.removeListener(_refresh);
    scroll.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    if (widget.demoProfiles != null || app.demo) {
      setState(() {
        _profiles = widget.demoProfiles ?? const [];
        _serverOk = true;
      });
      return;
    }
    final voice = await Speech.voiceLabel();
    if (mounted) setState(() => _voice = voice);
    final ps = await app.profiles.list().catchError((_) => <Profile>[]);
    if (mounted) setState(() => _profiles = ps);
    final ok = await app.api.health();
    if (mounted) setState(() => _serverOk = ok);
  }

  Future<void> _push(Widget page) async {
    await Navigator.push(
        context, MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) await _reload();
  }

  Future<void> _disconnect(BallLink l) async {
    final name = app.ballLabel(l);
    final ok = await setConfirm(context,
        title: '“$name” 연결을 끊을까요?',
        body: '공은 그대로예요.\n다시 흔들어서 깨우면 또 연결할 수 있어요.',
        yes: '연결 끊기');
    if (!ok) return;
    if (l.isVirtual) await app.settings.setVirtualBall(false);
    await app.disconnectBall(l.slot);
    if (mounted) setToast(context, '$name 연결을 끊었어요');
  }

  Future<void> _setVirtual(bool v) async {
    await app.settings.setVirtualBall(v);
    if (v && app.balls.connected.isEmpty) {
      await app.balls.addVirtual('A');
    }
    if (!v) {
      for (final s in const ['A', 'B']) {
        if (app.balls.link(s)?.isVirtual == true) {
          await app.balls.remove(s);
        }
      }
    }
  }

  Future<void> _editServer() async {
    final v = await _serverDialog(context);
    if (v == null || v.trim().isEmpty) return;
    await app.settings.setServerUrl(v);
    unawaited(app.refreshMe());
    if (!mounted) return;
    setState(() => _serverOk = null);
    final ok = await app.api.health();
    if (mounted) setState(() => _serverOk = ok);
  }

  void _copyId() {
    Clipboard.setData(ClipboardData(text: app.settings.deviceId));
    setToast(context, '기기 ID를 복사했어요');
  }

  void _licenses() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Theme(
          data: _licenseTheme(),
          child: LicensePage(
            applicationName: 'SmartBall Play',
            applicationVersion: AppServices.appVersion,
            applicationIcon: Padding(
              padding: const EdgeInsets.all(12),
              child: Image.asset('assets/ball/ball.png', width: 64, height: 64),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final balls = app.balls.connected;
    final s = app.settings;
    return SetPage(
      title: '설정',
      controller: scroll,
      children: [
        // ---- 우리 집 아이들
        SetSection(
          label: '우리 집 아이들',
          trailing: Text('${_profiles.length}/${ProfilesRepo.maxProfiles}',
              style: T.m(12, color: C.muted)),
          children: [
            for (final p in _profiles)
              SetRow(
                leading: SizedBox(
                  width: 32,
                  height: 32,
                  child: Avatar(p.nickname, C.profileColor(p.color), size: 28),
                ),
                title: p.nickname,
                chevron: true,
                semantics: '${p.nickname} 이름 바꾸기',
                onTap: () => _push(NicknameScreen(profile: p)),
              ),
            if (_profiles.length < ProfilesRepo.maxProfiles)
              SetRow(
                leading: const _Plus(),
                title: '이름 더하기',
                titleColor: C.listen,
                sub: _profiles.isEmpty ? '같이 노는 사람마다 이름을 하나씩' : null,
                onTap: () => _push(const NicknameScreen()),
              ),
          ],
        ),

        // ---- 공
        SetSection(
          label: '공',
          children: [
            for (final l in balls) _ballRow(l),
            if (balls.length < 2)
              SetRow(
                leading: const _Plus(),
                title: balls.isEmpty ? '공 연결하기' : '공 하나 더 연결하기',
                titleColor: C.listen,
                sub: balls.isEmpty
                    ? '공을 흔들어서 깨우면 찾아요'
                    : '얼음 땡처럼 공 두 개로 하는 게임용',
                onTap: () => _push(const WelcomeScreen(addBall: true)),
              ),
          ],
        ),

        // ---- 소리와 진동
        SetSection(
          label: '소리와 진동',
          children: [
            SetRow(
              icon: Ic.volume,
              color: C.speak,
              title: '소리',
              sub: '효과음과 게임 안내 목소리',
              trailing: SetSwitch(value: s.sound, onChanged: s.setSound),
              onTap: () => s.setSound(!s.sound),
            ),
            SetRow(
              icon: Ic.mic,
              color: C.listen,
              title: '공이 말하기',
              sub: _voice == null
                  ? '안내 목소리가 폰 대신 공에서 나요'
                  : '목소리: $_voice',
              trailing:
                  SetSwitch(value: s.ballVoice, onChanged: s.setBallVoice),
              onTap: () => s.setBallVoice(!s.ballVoice),
            ),
            SetRow(
              icon: SetIc.vibrate,
              color: C.think,
              title: '진동',
              sub: '버튼을 누를 때 톡',
              trailing: SetSwitch(value: s.haptics, onChanged: s.setHaptics),
              onTap: () => s.setHaptics(!s.haptics),
            ),
          ],
        ),

        // ---- 도움말
        SetSection(
          label: '도움말',
          children: [
            SetRow(
              icon: SetIc.help,
              color: C.win,
              title: '자주 묻는 질문',
              sub: '공 찾기 · 충전 · 매트 · 카메라 게임',
              chevron: true,
              onTap: () => _push(const HelpScreen()),
            ),
          ],
        ),

        // ---- 앱 정보
        SetSection(
          label: '앱 정보',
          children: [
            SetRow(
              icon: SetIc.info,
              color: C.soft,
              title: '버전',
              value: AppServices.appVersion,
              valueStyle: T.m(13.5, color: C.muted),
            ),
            SetRow(
              icon: SetIc.shield,
              color: C.soft,
              title: '개인정보 처리방침',
              chevron: true,
              onTap: () => _push(const LegalScreen(kind: LegalKind.privacy)),
            ),
            SetRow(
              icon: SetIc.doc,
              color: C.soft,
              title: '이용약관',
              chevron: true,
              onTap: () => _push(const LegalScreen(kind: LegalKind.terms)),
            ),
            SetRow(
              icon: SetIc.code,
              color: C.soft,
              title: '오픈소스 라이선스',
              chevron: true,
              onTap: _licenses,
            ),
          ],
        ),

        // ---- 고급 (접혀 있음)
        _advancedSection(),

        // ---- 처음부터 다시 하기
        const SizedBox(height: 14),
        SetSection(
          gap: 12,
          children: [
            SetRow(
              icon: Ic.redo,
              color: C.lose,
              title: '처음부터 다시 하기',
              titleColor: C.lose,
              sub: '이 폰의 이름 · 게임 · 기록을 모두 지워요',
              chevron: true,
              onTap: () => _push(ResetScreen(
                  profiles: widget.demoProfiles ?? _profiles,
                  gameCount: widget.demoProfiles != null ? 2 : null)),
            ),
          ],
        ),
        Text('로그인이 없어서, 지우면 처음 산 날처럼 돼요.',
            textAlign: TextAlign.center, style: T.b(12, color: C.faint)),
      ],
    );
  }

  Widget _ballRow(BallLink l) {
    final demo = app.demo;
    final batt = demo ? 82 : l.status?.battery;
    final fw = demo ? '4.0.0' : l.status?.firmware;
    final sub = l.isVirtual && !demo
        ? '가상 공 · 공 없이 해 보기'
        : [
            batt == null ? '배터리 ?' : '배터리 $batt%',
            if (!demo && l.status?.power == BallPower.charging) '충전 중',
            if (fw != null) '펌웨어 $fw',
          ].join(' · ');
    return SetTap(
      semantics: '${app.ballLabel(l)} 이름 바꾸기',
      onTap: () => _push(BallNameScreen(ball: l, slot: l.slot)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              height: 32,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Image.asset('assets/ball/ball.png', width: 32, height: 32),
                  const Positioned(
                      right: -1, bottom: -1, child: Led(C.win, size: 8)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(app.ballLabel(l),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.b(15.5,
                                weight: FontWeight.w500, height: 1.3)),
                      ),
                      const SizedBox(width: 6),
                      Ic(SetIc.edit, size: 13, color: C.faint),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text.rich(monoMix(sub, 12.5, color: C.muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Pill(
              text: '연결 끊기',
              color: C.lose,
              fontSize: 12.5,
              bg: C.lose.withOpacity(0.08),
              border: C.lose.withOpacity(0.25),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              onTap: () => _disconnect(l),
            ),
          ],
        ),
      ),
    );
  }

  Widget _advancedSection() {
    final s = app.settings;
    final id = s.deviceId;
    final shortId = id.length > 8 ? id.substring(0, 8) : (id.isEmpty ? '-' : id);
    final serverColor = _serverOk == null
        ? C.muted
        : _serverOk!
            ? C.win
            : C.lose;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SetSection(
            gap: 0,
            children: [
              SetRow(
                icon: SetIc.gear,
                color: C.muted,
                title: '고급 설정',
                sub: '게임 서버 · 가상 공 · 기기 ID',
                semantics: _advanced ? '고급 설정 접기' : '고급 설정 펼치기',
                trailing: AnimatedRotation(
                  turns: _advanced ? 0.25 : 0,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  child: Ic(Ic.chevron, size: 15, color: C.faint),
                ),
                onTap: () => setState(() => _advanced = !_advanced),
              ),
              ClipRect(
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: !_advanced
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SetRow(
                              icon: SetIc.server,
                              color: C.listen,
                              title: '게임 서버',
                              sub: _serverOk == null
                                  ? '확인하는 중…'
                                  : _serverOk!
                                      ? '연결됨'
                                      : '연결 안 됨 · 눌러서 주소 고치기',
                              value: s.shortServer,
                              valueStyle: T.m(12, color: serverColor),
                              chevron: true,
                              onTap: _editServer,
                            ),
                            const SetDivider(),
                            SetRow(
                              icon: SetIc.cube,
                              color: C.think,
                              title: '가상 공',
                              sub: '공 없이 화면에서 해 보기',
                              trailing: SetSwitch(
                                  value: s.virtualBall,
                                  onChanged: _setVirtual),
                              onTap: () => _setVirtual(!s.virtualBall),
                            ),
                            const SetDivider(),
                            SetRow(
                              icon: SetIc.idCard,
                              color: C.soft,
                              title: '기기 ID',
                              sub: '문의할 때 알려 주세요',
                              value: shortId,
                              valueStyle: T.m(13, color: C.muted),
                              trailing: Ic(SetIc.copy, size: 16, color: C.faint),
                              semantics: '기기 ID 복사',
                              onTap: _copyId,
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "+" 동그라미 (더하기 줄 맨 앞).
class _Plus extends StatelessWidget {
  const _Plus();
  @override
  Widget build(BuildContext context) => DashedBox(
        radius: 16,
        color: C.listen.withOpacity(0.55),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(child: Ic(SetIc.plus, size: 16, color: C.listen)),
        ),
      );
}

/// 게임 서버 주소 고치기 창. 저장하면 주소, 아니면 null.
Future<String?> _serverDialog(BuildContext context) {
  final c = TextEditingController(text: app.settings.serverUrl);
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
            Text('게임 서버', style: T.d(22)),
            const SizedBox(height: 6),
            Text('게임을 만들고 기록을 모으는 서버 주소예요',
                style: T.b(13, color: C.muted)),
            const SizedBox(height: 14),
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              style: T.m(15),
              cursorColor: C.listen,
              decoration: InputDecoration(
                filled: true,
                fillColor: C.panel2,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: C.line2)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: C.line2)),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink('처음 주소로',
                  onTap: () => c.text = Settings.defaultServerUrl),
            ),
            const SizedBox(height: 8),
            BigButton(
              label: '저장',
              color: C.text,
              textColor: C.bg,
              height: 52,
              fontSize: 19,
              onTap: () => Navigator.pop(ctx, c.text),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 라이선스 화면도 앱처럼 어둡게.
ThemeData _licenseTheme() {
  final base = buildTheme();
  return base.copyWith(
    cardColor: C.panel,
    canvasColor: C.bg,
    scaffoldBackgroundColor: C.bg,
    dividerColor: C.divider,
    appBarTheme: AppBarTheme(
      backgroundColor: C.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: C.text,
      elevation: 0,
      titleTextStyle: T.d(22),
    ),
    listTileTheme: const ListTileThemeData(
        textColor: C.text, iconColor: C.muted, tileColor: Colors.transparent),
    colorScheme: base.colorScheme.copyWith(surface: C.bg, primary: C.listen),
  );
}
