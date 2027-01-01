import 'package:flutter/material.dart';

import '../../services/repos.dart';
import '../icons.dart';
import '../theme.dart';
import '../widgets.dart';

/// 닉네임 동그라미 (첫 글자).
class Avatar extends StatelessWidget {
  const Avatar(this.profile, {super.key, this.size = 44});
  final Profile profile;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = C.profileColor(profile.color);
    final first = profile.nickname.characters.isEmpty
        ? '?'
        : profile.nickname.characters.first;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withOpacity(0.18),
        shape: BoxShape.circle,
        border: Border.all(color: c, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(first, style: T.d(size * 0.45, color: c, height: 1.1)),
    );
  }
}

/// 게임 시작 전 "누가 놀아?". 고른 순서대로 1번, 2번 자리.
class WhoPlaysView extends StatefulWidget {
  const WhoPlaysView({
    super.key,
    required this.profiles,
    required this.need,
    required this.onDone,
    this.initial = const [],
    this.title,
  });

  final List<Profile> profiles;

  /// 이 게임의 사람 수 (고를 수 있는 최대).
  final int need;
  final ValueChanged<List<Profile>> onDone;
  final List<String> initial;
  final String? title;

  @override
  State<WhoPlaysView> createState() => _WhoPlaysViewState();
}

class _WhoPlaysViewState extends State<WhoPlaysView> {
  late final _picked = <String>[...widget.initial.take(widget.need)];

  void _toggle(Profile p) {
    setState(() {
      if (_picked.contains(p.id)) {
        _picked.remove(p.id);
      } else if (widget.need == 1) {
        _picked
          ..clear()
          ..add(p.id);
      } else if (_picked.length < widget.need) {
        _picked.add(p.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final need = widget.need;
    final byId = {for (final p in widget.profiles) p.id: p};
    final n = _picked.length;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 12, 20, context.bottomPad(30)),
      decoration: const BoxDecoration(
        color: C.panel,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: C.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                  color: C.dim, borderRadius: BorderRadius.circular(3)),
            ),
          ),
          const SizedBox(height: 18),
          Text('누가 놀아?', style: T.d(28)),
          const SizedBox(height: 6),
          Text(
            widget.title != null
                ? '${widget.title} · ${need == 1 ? '한 명 골라 줘' : '$need명까지 골라 줘'}'
                : (need == 1 ? '한 명 골라 줘' : '$need명까지 골라 줘'),
            style: T.b(14, color: C.muted),
          ),
          const SizedBox(height: 18),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.0,
            children: [
              for (final p in widget.profiles) _tile(p, _picked.indexOf(p.id)),
            ],
          ),
          const SizedBox(height: 18),
          BigButton(
            label: n == 0
                ? '골라 줘'
                : n == 1
                    ? '${byId[_picked.first]?.nickname ?? ''} 시작!'
                    : '$n명 시작!',
            color: n == 0 ? C.off : C.speak,
            textColor:
                n == 0 ? const Color(0xFF8C94A6) : const Color(0xFF1B1606),
            height: 58,
            fontSize: 22,
            onTap: n == 0
                ? null
                : () => widget.onDone([for (final id in _picked) byId[id]!]),
          ),
          const SizedBox(height: 6),
          Center(
            child: TextLink('이름 없이 할래',
                color: C.muted, size: 14, onTap: () => widget.onDone(const [])),
          ),
        ],
      ),
    );
  }

  Widget _tile(Profile p, int order) {
    final on = order >= 0;
    final c = C.profileColor(p.color);
    return Press(
      onTap: () => _toggle(p),
      child: Container(
        decoration: BoxDecoration(
          color: on ? c.withOpacity(0.14) : C.panel2,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? c : C.line2, width: on ? 2 : 1),
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Avatar(p, size: 46),
                  const SizedBox(height: 8),
                  Text(p.nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.d(17)),
                ],
              ),
            ),
            if (on)
              Positioned(
                right: 8,
                top: 8,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: widget.need > 1
                      ? Text('${order + 1}', style: T.m(12, color: C.bg))
                      : Ic(Ic.check, size: 13, color: C.bg),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 이름 정하기 (처음 실행, 공 탭에서 더하기·바꾸기).
class NicknameView extends StatefulWidget {
  const NicknameView({
    super.key,
    required this.onSave,
    this.initialName = '',
    this.initialColor = 0,
    this.title = '이름을 정해 줘',
    this.subtitle = '게임 기록이 이 이름에 쌓여요',
    this.button = '이 이름으로 할래',
    this.onDelete,
    this.onBack,
    this.error,
  });

  final Future<String?> Function(String name, int color) onSave;
  final String initialName;
  final int initialColor;
  final String title, subtitle, button;
  final VoidCallback? onDelete;
  final VoidCallback? onBack;
  final String? error;

  @override
  State<NicknameView> createState() => _NicknameViewState();
}

class _NicknameViewState extends State<NicknameView> {
  late final _c = TextEditingController(text: widget.initialName);
  late int _color = widget.initialColor;
  late String? _error = widget.error;
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final err = await widget.onSave(_c.text, _color);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = C.profileColor(_color);
    final name = _c.text.trim();
    final first = name.isEmpty ? '?' : name.characters.first;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          24, context.topPad(58), 24, context.bottomPad(38)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 44,
            child: Row(
              children: [
                if (widget.onBack != null)
                  CircleButton(
                      icon: Ic.back, onTap: widget.onBack, semantics: '뒤로'),
                const Spacer(),
                if (widget.onDelete != null)
                  TextLink('지우기',
                      color: C.lose, size: 15, onTap: widget.onDelete),
              ],
            ),
          ),
          const SizedBox(height: 26),
          Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                color: c.withOpacity(0.16),
                shape: BoxShape.circle,
                border: Border.all(color: c, width: 3),
                boxShadow: [
                  BoxShadow(color: c.withOpacity(0.35), blurRadius: 40)
                ],
              ),
              alignment: Alignment.center,
              child: Text(first, style: T.d(60, color: c, height: 1.1)),
            ),
          ),
          const SizedBox(height: 26),
          Text(widget.title, textAlign: TextAlign.center, style: T.d(32)),
          const SizedBox(height: 8),
          Text(widget.subtitle,
              textAlign: TextAlign.center, style: T.b(15, color: C.muted)),
          const SizedBox(height: 26),
          TextField(
            controller: _c,
            maxLength: ProfilesRepo.maxLength,
            textAlign: TextAlign.center,
            style: T.d(26),
            cursorColor: c,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              counterText: '',
              hintText: '예) 하늘',
              hintStyle: T.d(26, color: const Color(0xFF4A5163)),
              filled: true,
              fillColor: C.panel,
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: const BorderSide(color: C.line)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: c, width: 2)),
            ),
          ),
          SizedBox(
            height: 28,
            child: Center(
              child: Text(_error ?? '10글자까지, 별명도 좋아요',
                  style: T.b(13, color: _error != null ? C.lose : C.muted)),
            ),
          ),
          const SizedBox(height: 6),
          Text('색 고르기', style: T.b(13, color: C.muted)),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < C.profile.length; i++)
                Press(
                  onTap: () => setState(() => _color = i),
                  semantics: '색 ${i + 1}',
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: i == _color ? C.text : Colors.transparent,
                          width: 2),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Container(
                      decoration: BoxDecoration(
                          color: C.profile[i], shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: i == _color
                          ? Ic(Ic.check, size: 18, color: C.bg)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          const Spacer(),
          BigButton(
            label: widget.button,
            color: name.isEmpty ? C.off : C.text,
            textColor: name.isEmpty ? const Color(0xFF8C94A6) : C.bg,
            height: 58,
            fontSize: 21,
            onTap: name.isEmpty || _busy ? null : _save,
          ),
        ],
      ),
    );
  }
}
