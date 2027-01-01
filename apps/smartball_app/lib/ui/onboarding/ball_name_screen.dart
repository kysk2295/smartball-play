import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ball/ball_link.dart';
import '../../protocol/messages.dart';
import '../../services/app_state.dart';
import '../ball_stage.dart';
import '../home/home_tab.dart' show cssAt;
import '../icons.dart';
import '../look.dart';
import '../theme.dart';
import '../widgets.dart';

/// 공 이름 짓기 ("콩이"). 처음 연결 직후([first])와 공 탭·설정의 이름 바꾸기에서 쓴다.
class BallNameScreen extends StatefulWidget {
  const BallNameScreen(
      {super.key, this.ball, this.slot = 'A', this.first = false, this.onDone});

  /// 이름을 지을 공. 없으면 [slot] 자리 (가상 공 등).
  final BallLink? ball;
  final String slot;
  final bool first;

  /// 다 지으면 (없으면 뒤로).
  final VoidCallback? onDone;

  /// 공 이름 글자 수 (서버는 20자까지, 화면에는 8자).
  static const maxLength = 8;

  /// 추천 이름.
  static const suggestions = ['콩이', '통통이', '반짝이', '데굴이', '별이', '방울이'];

  @override
  State<BallNameScreen> createState() => _BallNameScreenState();
}

/// 받침 있으면 "이야", 없으면 "야" ("콩이야", "별님이야").
String _ya(String w) {
  if (w.isEmpty) return w;
  final c = w.codeUnitAt(w.length - 1);
  if (c < 0xAC00 || c > 0xD7A3) return '$w야';
  return (c - 0xAC00) % 28 == 0 ? '$w야' : '$w이야';
}

/// 공이 하는 인사 ("안녕, 나는 콩이야!").
String ballGreeting(String name) => '안녕, 나는 ${_ya(name)}!';

class _BallNameScreenState extends State<BallNameScreen> {
  late final _c = TextEditingController(
      text: app.settings.ballNameOf(chipId: widget.ball?.chipId, slot: _slot) ??
          '');
  final _focus = FocusNode();
  String? _error;
  bool _busy = false;
  bool _saved = false;

  String get _slot => widget.ball?.slot ?? widget.slot;

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _name => _c.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  void _pick(String s) {
    _c.value = TextEditingValue(
        text: s, selection: TextSelection.collapsed(offset: s.length));
    setState(() => _error = null);
  }

  void _finish() {
    if (!mounted) return;
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      Navigator.maybePop(context, _saved);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final name = _name;
    if (name.isEmpty) {
      setState(() => _error = '공 이름을 써 줘');
      if (app.settings.haptics) HapticFeedback.lightImpact();
      return;
    }
    if (name.characters.length > BallNameScreen.maxLength) {
      setState(() => _error = '${BallNameScreen.maxLength}글자까지 돼');
      return;
    }
    setState(() => _busy = true);
    FocusScope.of(context).unfocus();
    final b = widget.ball;
    try {
      if (b != null) {
        await app.renameBall(b, name);
      } else {
        await app.settings.setBallName(slot: _slot, name: name);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '저장하지 못했어, 다시 해 볼래?';
        });
      }
      return;
    }
    if (!mounted) return;
    // 진짜 공은 반짝이고, 공이 인사한다
    if (!app.demo) {
      if (b != null) unawaited(b.send(const PatCommand(BallPattern.ok)));
      unawaited(app.speech.say(ballGreeting(name)));
    }
    setState(() => _saved = true);
    await Future<void>.delayed(MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 300)
        : const Duration(milliseconds: 1100));
    _finish();
  }

  @override
  Widget build(BuildContext context) {
    final name = _name;
    final kb = MediaQuery.viewInsetsOf(context).bottom > 0;
    const ballSize = 176.0;
    final first = widget.first;
    final glow = _saved ? C.win : C.speak;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: StageBackground(
        color: _saved ? const Color(0xFF123526) : const Color(0xFF1A2234),
        center: cssAt(50, 24),
        rx: 1.1,
        ry: 0.55,
        stop: 0.72,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                22, context.topPad(58), 22, kb ? 12 : context.bottomPad(34)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      if (!first)
                        CircleButton(
                            icon: Ic.back,
                            onTap: () => Navigator.maybePop(context),
                            semantics: '뒤로'),
                      if (first)
                        const Pill(
                          text: '2 / 3  공 이름',
                          color: C.muted,
                          fontSize: 12,
                          padding:
                              EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        ),
                      const Spacer(),
                      if (first)
                        TextLink('나중에 지을게',
                            color: C.muted,
                            size: 15,
                            onTap: _busy ? null : _finish),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 키보드가 올라오면 큰 공 대신 말풍선 옆 작은 공
                        if (!kb)
                          SizedBox(
                            height: ballSize + 44,
                            child: Stack(
                              alignment: Alignment.center,
                              clipBehavior: Clip.none,
                              children: [
                                Halo(glow.withOpacity(0.24),
                                    size: ballSize * 1.7, stop: 0.62),
                                BallStage(
                                  mood: _saved ? BallMood.win : BallMood.idle,
                                  size: ballSize,
                                  tilt: -14,
                                  decor: false,
                                  glow: glow,
                                ),
                              ],
                            ),
                          ),
                        _Bubble(
                          text: name.isEmpty
                              ? '이름을 지어 주면 인사할게!'
                              : ballGreeting(name),
                          live: name.isNotEmpty,
                          color: glow,
                          ball: kb
                              ? Image.asset('assets/ball/ball.png',
                                  width: 34, height: 34)
                              : null,
                        ),
                        SizedBox(height: kb ? 8 : 18),
                        Text(
                            _saved
                                ? '반가워, ${name.isEmpty ? '공' : name}!'
                                : first
                                    ? '공 이름을 지어 줘!'
                                    : '공 이름 바꾸기',
                            textAlign: TextAlign.center,
                            style: T.d(kb ? 24 : 31)),
                        if (!kb) ...[
                          const SizedBox(height: 6),
                          Text(first ? '이름을 부르면 공이 더 신나 해' : '마음에 드는 이름으로 바꿔 줘',
                              textAlign: TextAlign.center,
                              style: T.b(15, color: C.muted)),
                        ],
                        SizedBox(height: kb ? 10 : 16),
                        _NameField(
                          controller: _c,
                          focus: _focus,
                          color: glow,
                          error: _error != null,
                          onChanged: (_) => setState(() => _error = null),
                          onSubmitted: (_) => _save(),
                        ),
                        SizedBox(
                          height: 30,
                          child: Center(
                            child: Text(
                                _error ??
                                    '${BallNameScreen.maxLength}글자까지 지을 수 있어',
                                style: T.b(13,
                                    color: _error != null ? C.lose : C.faint)),
                          ),
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in BallNameScreen.suggestions)
                              _Chip(
                                  label: s,
                                  on: s == name,
                                  onTap: _busy ? null : () => _pick(s)),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                BigButton(
                  label: _saved ? '좋아!' : '이 이름으로 할래',
                  icon: _saved ? Ic.check : null,
                  color: _saved
                      ? C.win
                      : name.isEmpty
                          ? C.off
                          : C.text,
                  textColor: _saved
                      ? const Color(0xFF062014)
                      : name.isEmpty
                          ? const Color(0xFF8C94A6)
                          : C.bg,
                  height: 58,
                  fontSize: 21,
                  onTap: _busy ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 공이 하는 말 풍선.
class _Bubble extends StatelessWidget {
  const _Bubble(
      {required this.text, required this.live, required this.color, this.ball});
  final String text;
  final bool live;
  final Color color;
  final Widget? ball;

  @override
  Widget build(BuildContext context) => Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: live ? color.withOpacity(0.14) : C.glass,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: live ? color.withOpacity(0.45) : C.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (ball != null) ...[ball!, const SizedBox(width: 10)],
              Text(text,
                  style:
                      live ? T.d(18, color: color) : T.b(14, color: C.muted)),
            ],
          ),
        ),
      );
}

/// 큰 이름 칸 (글자 수 표시).
class _NameField extends StatelessWidget {
  const _NameField({
    required this.controller,
    required this.focus,
    required this.color,
    required this.error,
    required this.onChanged,
    required this.onSubmitted,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final Color color;
  final bool error;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final n = controller.text.trim().characters.length;
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: c, width: w));
    return TextField(
      controller: controller,
      focusNode: focus,
      maxLength: BallNameScreen.maxLength,
      textAlign: TextAlign.center,
      textInputAction: TextInputAction.done,
      style: T.d(28),
      cursorColor: color,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        counterText: '',
        hintText: '예) 콩이',
        hintStyle: T.d(28, color: const Color(0xFF4A5163)),
        filled: true,
        fillColor: C.s1,
        contentPadding:
            const EdgeInsets.symmetric(vertical: 16, horizontal: 56),
        suffixIcon: SizedBox(
          width: 56,
          child: Center(
            child: Text('$n/${BallNameScreen.maxLength}',
                style: T.m(12, color: C.faint)),
          ),
        ),
        prefixIcon: const SizedBox(width: 56),
        enabledBorder: b(error ? C.lose : C.line),
        focusedBorder: b(error ? C.lose : color, 2),
      ),
    );
  }
}

/// 추천 이름 칩.
class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        semantics: '$label 이름 고르기',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: on ? C.speak.withOpacity(0.16) : C.glass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? C.speak : C.line3),
          ),
          child: Text(label, style: T.d(17, color: on ? C.speak : C.soft)),
        ),
      );
}
