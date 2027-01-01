import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../home/home_tab.dart' show cssAt;
import '../icons.dart';
import '../look.dart';
import '../theme.dart';
import '../widgets.dart';

/// 이름 정하기 · 바꾸기 화면. 저장하면 true로 닫힌다.
///
/// [first]면 처음 실행: "너는 누구야?" + 여러 명 넣기, 끝나면 [onDone].
class NicknameScreen extends StatefulWidget {
  const NicknameScreen(
      {super.key, this.profile, this.first = false, this.onDone});
  final Profile? profile;

  /// 처음 실행 (뒤로 가기 없음).
  final bool first;
  final VoidCallback? onDone;

  @override
  State<NicknameScreen> createState() => _NicknameScreenState();
}

const _plus =
    '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
    'stroke-width="2.4" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>';

class _NicknameScreenState extends State<NicknameScreen> {
  late final _c = TextEditingController(text: widget.profile?.nickname ?? '');
  final _focus = FocusNode();
  late int _color = widget.profile?.color ?? 0;

  /// 이 폰에 있는 이름들 (같은 이름 검사 · 처음 실행 목록).
  List<Profile> _all = [];

  /// 처음 실행에서 이번에 넣은 아이들.
  final _added = <Profile>[];
  String? _error;
  bool _tried = false; // 한 번 눌러 봤으면 빈 칸도 알려 준다
  bool _busy = false;

  bool get _edit => widget.profile != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final ps = await app.profiles.list().catchError((_) => <Profile>[]);
    if (!mounted) return;
    setState(() {
      _all = ps;
      if (!_edit) _color = _freeColor();
    });
  }

  /// 아직 아무도 안 쓴 색 (다 쓰면 0).
  int _freeColor() {
    final used = {for (final p in _all) p.color % C.profile.length};
    for (var i = 0; i < C.profile.length; i++) {
      if (!used.contains(i)) return i;
    }
    return 0;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _name => _c.text.trim();

  /// 지금 칸의 문제 (빈 칸은 눌러 본 뒤에만).
  String? _live() {
    final n = _name;
    if (n.isEmpty) return _tried ? '이름을 써 줘' : null;
    return checkNickname(n, _all, exceptId: widget.profile?.id);
  }

  bool get _full => _all.length >= ProfilesRepo.maxProfiles;

  /// 칸의 이름을 저장한다. 성공하면 그 사람, 아니면 null (오류는 화면에).
  Future<Profile?> _saveField() async {
    final why = checkNickname(_name, _all, exceptId: widget.profile?.id);
    if (why != null) {
      setState(() {
        _tried = true;
        _error = why;
      });
      if (app.settings.haptics) HapticFeedback.lightImpact();
      return null;
    }
    setState(() => _busy = true);
    try {
      final p = widget.profile;
      final saved = p == null
          ? await app.profiles.add(_name, _color)
          : await app.profiles.update(p.id, nickname: _name, color: _color);
      if (!mounted) return saved;
      setState(() {
        _busy = false;
        _error = null;
        _all = [
          for (final q in _all)
            if (q.id != saved.id) q,
          saved
        ];
      });
      return saved;
    } on ProfileError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '저장하지 못했어요';
        });
      }
    }
    return null;
  }

  void _done() {
    if (widget.onDone != null) {
      widget.onDone!();
    } else if (mounted) {
      Navigator.pop(context, true);
    }
  }

  /// 아래 큰 버튼.
  Future<void> _main() async {
    if (_busy) return;
    // 처음 실행: 칸이 비어 있어도 이미 넣은 아이가 있으면 다음으로
    if (widget.first && _name.isEmpty && _added.isNotEmpty) {
      _done();
      return;
    }
    final p = await _saveField();
    if (p == null || !mounted) return;
    _done();
  }

  /// 한 명 더 넣기: 칸의 이름을 목록에 넣고 칸을 비운다.
  Future<void> _addMore() async {
    if (_busy) return;
    final p = await _saveField();
    if (p == null || !mounted) return;
    setState(() {
      _added.add(p);
      _c.clear();
      _tried = false;
      _color = _freeColor();
    });
    _focus.requestFocus();
  }

  Future<void> _remove(Profile p) async {
    try {
      await app.profiles.delete(p.id);
    } on ProfileError catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _added.removeWhere((q) => q.id == p.id);
      _all.removeWhere((q) => q.id == p.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.first;
    final kb = MediaQuery.viewInsetsOf(context).bottom > 0;
    final c = C.profileColor(_color);
    final name = _name;
    final err = _error ?? _live();
    final avatar = kb ? 84.0 : 116.0;
    final title = _edit
        ? '이름 바꾸기'
        : first
            ? (_added.isEmpty ? '너는 누구야?' : '또 누가 놀아?')
            : '새 친구 넣기';
    final sub = _edit
        ? '기록은 그대로 남아'
        : first
            ? '게임 기록이 이 이름에 쌓여'
            : '같이 놀 친구 이름을 써 줘';
    final label = _edit
        ? '바꾸기'
        : first
            ? (_added.isNotEmpty && name.isEmpty ? '다 됐어!' : '이 이름으로 할래')
            : '이름 더하기';
    final ready = name.isEmpty ? first && _added.isNotEmpty : err == null;
    final canAddMore = first && !_full;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: StageBackground(
        color: const Color(0xFF1A2234),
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
                            onTap: () => Navigator.pop(context),
                            semantics: '뒤로'),
                      if (first)
                        const Pill(
                          text: '3 / 3  내 이름',
                          color: C.muted,
                          fontSize: 12,
                          padding:
                              EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        ),
                      const Spacer(),
                      if (widget.profile case final p?)
                        TextLink('지우기',
                            color: C.lose,
                            size: 15,
                            onTap: () => _delete(context, p)),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: kb ? 4 : 14),
                        SizedBox(
                          height: avatar + 40,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Halo(c.withOpacity(0.30),
                                  size: avatar * 2.1, stop: 0.6),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                transitionBuilder: (w, a) => ScaleTransition(
                                    scale: Tween(begin: 0.8, end: 1.0).animate(
                                        CurvedAnimation(
                                            parent: a,
                                            curve: Curves.easeOutBack)),
                                    child:
                                        FadeTransition(opacity: a, child: w)),
                                child: Avatar(name, c,
                                    key: ValueKey(
                                        '${name.isEmpty ? '' : name.characters.first}$_color'),
                                    size: avatar),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: kb ? 6 : 12),
                        Text(title,
                            textAlign: TextAlign.center,
                            style: T.d(kb ? 26 : 31)),
                        if (!kb) ...[
                          const SizedBox(height: 6),
                          Text(sub,
                              textAlign: TextAlign.center,
                              style: T.b(15, color: C.muted)),
                        ],
                        const SizedBox(height: 16),
                        if (!(first && _full)) ...[
                          _Field(
                            controller: _c,
                            focus: _focus,
                            color: c,
                            error: err != null,
                            onChanged: (_) => setState(() => _error = null),
                            onSubmitted: (_) => _main(),
                          ),
                          SizedBox(
                            height: 30,
                            child: Center(
                              child: Text(
                                  err ??
                                      '${ProfilesRepo.maxLength}글자까지, 별명도 좋아',
                                  style: T.b(13,
                                      color: err != null ? C.lose : C.faint)),
                            ),
                          ),
                          _ColorRow(
                            selected: _color,
                            onPick: (i) => setState(() => _color = i),
                          ),
                        ] else
                          Text('${ProfilesRepo.maxProfiles}명까지 넣을 수 있어',
                              textAlign: TextAlign.center,
                              style: T.b(14, color: C.muted)),
                        if (first && _added.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          _AddedList(
                              kids: _added, onRemove: _busy ? null : _remove),
                        ],
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (canAddMore) ...[
                  GhostButton(
                    label: '한 명 더 넣기',
                    icon: _plus,
                    height: 50,
                    onTap: _busy || name.isEmpty ? null : _addMore,
                  ),
                  const SizedBox(height: 10),
                ],
                BigButton(
                  label: label,
                  color: ready ? C.text : C.off,
                  textColor: ready ? C.bg : const Color(0xFF8C94A6),
                  height: 58,
                  fontSize: 21,
                  onTap: _busy ? null : _main,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, Profile p) async {
    final ok = await showDialog<bool>(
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
              Center(
                  child: Avatar(p.nickname, C.profileColor(p.color), size: 56)),
              const SizedBox(height: 14),
              Text('“${p.nickname}” 지울까?',
                  style: T.d(22), textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text('지난 기록은 “모두”에 남아요',
                  style: T.b(14, color: C.muted), textAlign: TextAlign.center),
              const SizedBox(height: 18),
              BigButton(
                  label: '지우기',
                  color: C.lose,
                  textColor: C.bg,
                  height: 52,
                  fontSize: 19,
                  onTap: () => Navigator.pop(ctx, true)),
              const SizedBox(height: 10),
              GhostButton(
                  label: '그대로 두기', onTap: () => Navigator.pop(ctx, false)),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await app.profiles.delete(p.id);
    } on ProfileError catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (context.mounted) Navigator.pop(context, true);
  }
}

/// 큰 이름 칸.
class _Field extends StatelessWidget {
  const _Field({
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
    final over = n > ProfilesRepo.maxLength;
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: c, width: w));
    return TextField(
      controller: controller,
      focusNode: focus,
      // 너무 길면 막지 않고 알려 준다 (붙여넣기 포함), 그래도 끝없이는 안 됨
      inputFormatters: [
        LengthLimitingTextInputFormatter(ProfilesRepo.maxLength + 4)
      ],
      textAlign: TextAlign.center,
      textInputAction: TextInputAction.done,
      style: T.d(28),
      cursorColor: color,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: '예) 하늘',
        hintStyle: T.d(28, color: const Color(0xFF4A5163)),
        filled: true,
        fillColor: C.s1,
        contentPadding:
            const EdgeInsets.symmetric(vertical: 16, horizontal: 56),
        prefixIcon: const SizedBox(width: 56),
        suffixIcon: SizedBox(
          width: 56,
          child: Center(
            child: Text('$n/${ProfilesRepo.maxLength}',
                style: T.m(12, color: over ? C.lose : C.faint)),
          ),
        ),
        enabledBorder: b(error ? C.lose : C.line),
        focusedBorder: b(error ? C.lose : color, 2),
      ),
    );
  }
}

/// 색 고르기 (C.profile 6개).
class _ColorRow extends StatelessWidget {
  const _ColorRow({required this.selected, required this.onPick});
  final int selected;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Surface(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        flat: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('내 색', style: T.b(13, color: C.muted)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < C.profile.length; i++)
                  Press(
                    onTap: () => onPick(i),
                    semantics: '색 ${i + 1}',
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: i == selected ? C.text : Colors.transparent,
                            width: 2),
                      ),
                      padding: const EdgeInsets.all(4),
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: const Alignment(-0.3, -0.4),
                            colors: [
                              Color.lerp(C.profile[i], Colors.white, 0.35)!,
                              C.profile[i]
                            ],
                          ),
                          boxShadow: i == selected
                              ? [
                                  BoxShadow(
                                      color: C.profile[i].withOpacity(0.5),
                                      blurRadius: 12)
                                ]
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: i == selected
                            ? Ic(Ic.check, size: 17, color: C.bg)
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
}

/// 처음 실행에서 넣은 아이들 (빼기 가능).
class _AddedList extends StatelessWidget {
  const _AddedList({required this.kids, required this.onRemove});
  final List<Profile> kids;
  final void Function(Profile)? onRemove;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('같이 놀 친구 ${kids.length}명', style: T.b(13, color: C.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in kids)
                Container(
                  padding: const EdgeInsets.fromLTRB(6, 6, 4, 6),
                  decoration: BoxDecoration(
                    color: C.glass,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: C.line3),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Avatar(p.nickname, C.profileColor(p.color), size: 28),
                      const SizedBox(width: 9),
                      Text(p.nickname, style: T.b(15, weight: FontWeight.w500)),
                      Press(
                        onTap: onRemove == null ? null : () => onRemove!(p),
                        semantics: '${p.nickname} 빼기',
                        child: SizedBox(
                          width: 34,
                          height: 30,
                          child: Center(
                              child: Ic(Ic.close, size: 15, color: C.muted)),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
}
