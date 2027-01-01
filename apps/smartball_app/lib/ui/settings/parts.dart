import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_state.dart';
import '../icons.dart';
import '../look.dart' show Surface;
import '../theme.dart';
import '../widgets.dart';

// 설정 화면들이 같이 쓰는 조각: 화면 틀, 묶음 카드, 줄, 켜고 끄기, 아이콘.

/// 설정용 아이콘 (icons.dart와 같은 모양: viewBox 0 0 24 24, currentColor).
class SetIc {
  static String _w(String body, {double sw = 1.8}) =>
      '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="$sw" stroke-linecap="round" stroke-linejoin="round">$body</svg>';

  static final gear = _w('<circle cx="12" cy="12" r="3"/>'
      '<path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 '
      '1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06'
      'a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09'
      'A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68'
      'a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06'
      'a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09'
      'a1.65 1.65 0 0 0-1.51 1z"/>');
  static final help = _w(
      '<circle cx="12" cy="12" r="9"/><path d="M9.5 9.3a2.6 2.6 0 1 1 3.6 2.4c-.7.3-1.1.9-1.1 1.6v.4"/>'
      '<path d="M12 17h.01" stroke-width="2.4"/>');
  static final info = _w(
      '<circle cx="12" cy="12" r="9"/><path d="M12 11v5"/><path d="M12 7.8h.01" stroke-width="2.4"/>');
  static final shield =
      _w('<path d="M12 3l7 3v5c0 4.5-3 8.3-7 10-4-1.7-7-5.5-7-10V6z"/><path d="M9 12l2 2 4-4"/>');
  static final doc = _w(
      '<path d="M7 3h7l4 4v14H7z"/><path d="M14 3v4h4M10 12h5M10 16h5"/>');
  static final code = _w('<path d="M8 8l-4 4 4 4M16 8l4 4-4 4M13.5 5l-3 14"/>');
  static final server = _w(
      '<rect x="4" y="4" width="16" height="7" rx="2"/><rect x="4" y="13" width="16" height="7" rx="2"/>'
      '<path d="M8 7.5h.01M8 16.5h.01" stroke-width="2.4"/>');
  static final cube = _w(
      '<path d="M12 3l8 4.5v9L12 21l-8-4.5v-9z"/><path d="M4 7.5l8 4.5 8-4.5M12 12v9"/>');
  static final idCard = _w(
      '<rect x="3" y="5" width="18" height="14" rx="3"/><circle cx="9" cy="11" r="2"/>'
      '<path d="M6 16c.6-1.4 1.7-2 3-2s2.4.6 3 2M15 10h3M15 13.5h2"/>');
  static final copy = _w(
      '<rect x="9" y="9" width="11" height="11" rx="2.5"/><path d="M5 15V6a2 2 0 0 1 2-2h8"/>');
  static final plus = _w('<path d="M12 5v14M5 12h14"/>', sw: 2.2);
  static final mail =
      _w('<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M4 7.5l8 6 8-6"/>');
  static final vibrate = _w(
      '<rect x="8" y="4" width="8" height="16" rx="2.2"/><path d="M4.5 9v6M19.5 9v6"/>');
  static final trash = _w(
      '<path d="M5 7h14M10 7V5h4v2M7 7l1 13h8l1-13M10.5 11v5M13.5 11v5"/>');
  static final heart = _w(
      '<path d="M12 20s-7-4.4-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 10c0 5.6-7 10-7 10z"/>');
  static final edit =
      _w('<path d="M4 20h4L19 9l-4-4L4 16z"/><path d="M13.5 6.5l4 4"/>', sw: 2);
  static final x = _w('<path d="M7 7l10 10M17 7L7 17"/>', sw: 2.4);
}

/// 설정 화면 틀: 뒤로 + 제목 (위에 고정), 아래는 스크롤.
class SetPage extends StatelessWidget {
  const SetPage({
    super.key,
    required this.title,
    required this.children,
    this.controller,
    this.bottom,
  });
  final String title;
  final List<Widget> children;
  final ScrollController? controller;

  /// 아래에 붙는 것 (지우기 버튼 등). 있으면 목록 아래 여백을 줄인다.
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        resizeToAvoidBottomInset: false,
        body: StageBackground(
          color: C.top,
          center: const Alignment(0, -1.1),
          rx: 1.2,
          ry: 0.45,
          stop: 0.95,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(14, context.topPad(52), 18, 6),
                child: Row(
                  children: [
                    CircleButton(
                      icon: Ic.back,
                      semantics: '뒤로',
                      onTap: () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.d(26, height: 1.2)),
                    ),
                  ],
                ),
              ),
              Expanded(
                // 위 가장자리에서 글이 잘리지 않고 스르르 사라지게
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (r) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
                    stops: [0, 18 / r.height],
                  ).createShader(r),
                  child: ListView(
                    controller: controller,
                    padding: EdgeInsets.fromLTRB(18, 12, 18,
                        bottom == null ? context.bottomPad(48) : 20),
                    children: children,
                  ),
                ),
              ),
              if (bottom != null) bottom!,
            ],
          ),
        ),
      );
}

/// 묶음: 작은 제목 + 카드 하나에 줄 여러 개 (줄 사이는 선).
class SetSection extends StatelessWidget {
  const SetSection(
      {super.key,
      this.label,
      this.trailing,
      required this.children,
      this.gap = 26});
  final String? label;
  final Widget? trailing;
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: gap),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (label != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(label!,
                          style: T.b(13,
                              color: C.muted, weight: FontWeight.w600)),
                    ),
                    if (trailing != null) trailing!,
                  ],
                ),
              ),
            Surface(
              radius: 22,
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0) const SetDivider(),
                    children[i],
                  ],
                ],
              ),
            ),
          ],
        ),
      );
}

/// 줄 사이 선 (아이콘 오른쪽부터).
class SetDivider extends StatelessWidget {
  const SetDivider({super.key, this.indent = 60});
  final double indent;
  @override
  Widget build(BuildContext context) => Container(
        height: 1,
        margin: EdgeInsets.only(left: indent),
        color: C.divider,
      );
}

/// 작은 색 아이콘 칸 (줄 맨 앞).
class SetBadge extends StatelessWidget {
  const SetBadge(this.icon, this.color, {super.key, this.size = 32});
  final String icon;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.32),
          gradient: RadialGradient(
            center: const Alignment(-0.4, -0.6),
            radius: 1.2,
            colors: [color.withOpacity(0.30), color.withOpacity(0.10)],
          ),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        alignment: Alignment.center,
        child: Ic(icon, size: size * 0.56, color: color),
      );
}

/// 설정 한 줄: 아이콘 · 제목(+설명) · 값 · 꺾쇠. 누르면 살짝 밝아진다.
class SetRow extends StatelessWidget {
  const SetRow({
    super.key,
    this.icon,
    this.color = C.listen,
    this.leading,
    required this.title,
    this.titleColor = C.text,
    this.sub,
    this.value,
    this.valueStyle,
    this.trailing,
    this.chevron = false,
    this.onTap,
    this.semantics,
  });

  final String? icon;
  final Color color;
  final Widget? leading;
  final String title;
  final Color titleColor;
  final String? sub;
  final String? value;
  final TextStyle? valueStyle;
  final Widget? trailing;
  final bool chevron;
  final VoidCallback? onTap;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final lead = leading ?? (icon == null ? null : SetBadge(icon!, color));
    final body = Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
      child: Row(
        children: [
          if (lead != null) ...[lead, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    style: T.b(15.5,
                        color: titleColor,
                        weight: FontWeight.w500,
                        height: 1.3)),
                if (sub != null) ...[
                  const SizedBox(height: 2),
                  Text(sub!, style: T.b(12.5, color: C.muted, height: 1.35)),
                ],
              ],
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: 10),
            Text(value!, style: valueStyle ?? T.b(14, color: C.muted)),
          ],
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          if (chevron) ...[
            const SizedBox(width: 6),
            Ic(Ic.chevron, size: 15, color: C.faint),
          ],
        ],
      ),
    );
    if (onTap == null) return body;
    return SetTap(onTap: onTap!, semantics: semantics ?? title, child: body);
  }
}

/// 누르는 동안 옅게 밝아지는 껍데기 (카드 안 줄은 작아지면 어색해서).
class SetTap extends StatefulWidget {
  const SetTap(
      {super.key, required this.child, required this.onTap, this.semantics});
  final Widget child;
  final VoidCallback onTap;
  final String? semantics;
  @override
  State<SetTap> createState() => _SetTapState();
}

class _SetTapState extends State<SetTap> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.semantics,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: () {
            if (app.settings.haptics) HapticFeedback.selectionClick();
            widget.onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            color: _down ? const Color(0x0DFFFFFF) : const Color(0x00FFFFFF),
            child: widget.child,
          ),
        ),
      );
}

/// 켜고 끄기 (초록 = 켜짐). 손잡이가 미끄러지고 살짝 늘어난다.
class SetSwitch extends StatelessWidget {
  const SetSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: value,
        child: GestureDetector(
          onTap: () {
            if (app.settings.haptics) HapticFeedback.lightImpact();
            onChanged(!value);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: 50,
            height: 30,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: value ? C.win : C.off,
              borderRadius: BorderRadius.circular(15),
              boxShadow: [
                if (value)
                  BoxShadow(color: C.win.withOpacity(0.35), blurRadius: 12),
              ],
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: value ? Colors.white : C.muted,
                  shape: BoxShape.circle,
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x40000000),
                        blurRadius: 4,
                        offset: Offset(0, 1)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

/// 아래에서 잠깐 뜨는 알림.
void setToast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        content: Text(text), duration: const Duration(milliseconds: 1600)));
}

/// 예/아니요 확인 창 (닉네임 지우기 창과 같은 모양).
Future<bool> setConfirm(BuildContext context,
    {required String title,
    required String body,
    required String yes,
    String no = '그대로 두기',
    Color color = C.lose}) async {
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
            Text(title, style: T.d(22), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(body,
                style: T.b(14, color: C.muted, height: 1.5),
                textAlign: TextAlign.center),
            const SizedBox(height: 18),
            BigButton(
                label: yes,
                color: color,
                textColor: C.bg,
                height: 52,
                fontSize: 19,
                onTap: () => Navigator.pop(ctx, true)),
            const SizedBox(height: 10),
            GhostButton(label: no, onTap: () => Navigator.pop(ctx, false)),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}

/// 한글이 낱자에서 줄바꿈되지 않게: 낱말 안 글자 사이에 단어 이음(U+2060)을 넣는다.
/// 긴 글(도움말·약관)만 쓴다. 너무 긴 낱말은 그대로 둔다.
String keepWords(String s) => s
    .split(' ')
    .map((w) => w.characters.length > 12 ? w : w.characters.join('⁠'))
    .join(' ');
