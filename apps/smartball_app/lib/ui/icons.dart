import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 디자인 파일의 SVG 아이콘 그대로 (viewBox 0 0 24 24, currentColor).
class Ic extends StatelessWidget {
  const Ic(this.svg, {super.key, this.size = 24, required this.color});
  final String svg;
  final double size;
  final Color color;

  static String _wrap(String body,
          {double sw = 2, bool round = true, bool join = false}) =>
      '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="$sw"${round ? ' stroke-linecap="round"' : ''}'
      '${join ? ' stroke-linejoin="round"' : ''}>$body</svg>';

  static final mic = _wrap('<rect x="9" y="3" width="6" height="11" rx="3"/>'
      '<path d="M5 11a7 7 0 0 0 14 0M12 18v3"/>');
  static final talk = _wrap(
      '<path d="M12 4c5 0 8.5 3 8.5 7s-3.5 7-8.5 7c-.9 0-1.8-.1-2.6-.3L5 20l.9-3.7C4.4 15 3.5 13.1 3.5 11c0-4 3.5-7 8.5-7z"/>'
      '<path d="M8.5 11h.01M12 11h.01M15.5 11h.01"/>',
      join: true);
  static final keyboard = _wrap(
      '<rect x="3" y="6" width="18" height="12" rx="2"/><path d="M7 10h.01M11 10h.01M15 10h.01M7 14h10"/>',
      sw: 1.8);
  static final grid = _wrap(
      '<rect x="4" y="4" width="7" height="7" rx="2"/><rect x="13" y="4" width="7" height="7" rx="2"/>'
      '<rect x="4" y="13" width="7" height="7" rx="2"/><rect x="13" y="13" width="7" height="7" rx="2"/>',
      sw: 1.8,
      round: false);
  static final home = _wrap(
      '<circle cx="12" cy="12" r="8"/><path d="M4.5 13.5c5 2 10 2 15 0"/>',
      sw: 1.8,
      round: false);
  static final bars = _wrap('<path d="M6 20V11M12 20V5M18 20v-6"/>', sw: 1.8);
  static final bluetooth =
      _wrap('<path d="M7 7l10 10-5 4V3l5 4L7 17"/>', sw: 1.8, join: true);
  static final close = _wrap('<path d="M6 6l12 12M18 6L6 18"/>');
  static final pause = _wrap('<path d="M9 5v14M15 5v14"/>', sw: 2.2);
  static final back = _wrap('<path d="M15 5l-7 7 7 7"/>', sw: 2.2);
  static final check = _wrap('<path d="M5 12l5 5 9-10"/>', sw: 3);
  static final redo = _wrap('<path d="M20 11a8 8 0 1 0-2.3 5.7M20 5v6h-6"/>');
  // 게임 아이콘 10개 (docs/design/app_v2_polish.html와 같은 그림)
  static final bomb = _wrap(
      '<circle cx="10.5" cy="14" r="6.5"/><path d="M15 9.5l2.5-2.5M19 3.5l.5 1.5M21 6l-1.5.5M17.5 3l-.5 1.5"/>');
  static final bombSmall =
      _wrap('<circle cx="10.5" cy="14" r="6.5"/><path d="M15 9.5l2.5-2.5"/>');
  static final shake = _wrap(
      '<circle cx="12" cy="12" r="4.5"/><path d="M4 8c-1.3 2.5-1.3 5.5 0 8M20 8c1.3 2.5 1.3 5.5 0 8M7 10c-.6 1.3-.6 2.7 0 4M17 10c.6 1.3.6 2.7 0 4"/>');
  static final snow = _wrap(
      '<path d="M12 3v18M4.2 7.5l15.6 9M4.2 16.5l15.6-9M9.5 4.5L12 7l2.5-2.5M9.5 19.5L12 17l2.5 2.5"/>');
  static final spin = _wrap(
      '<path d="M12 12m-1.8 0a1.8 1.8 0 1 1 3.6 0a4.5 4.5 0 1 1-9 0a7.2 7.2 0 1 1 14.4 0a9 9 0 0 1-2.2 5.8"/>');
  static final egg = _wrap(
      '<path d="M12 3.5c3.6 0 6.5 5.2 6.5 9.5a6.5 6.5 0 0 1-13 0c0-4.3 2.9-9.5 6.5-9.5z"/><path d="M8.5 13l2 1.8 1.5-1.8 1.5 1.8 2-1.8"/>',
      join: true);
  static final target = _wrap(
      '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="4.8"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/>',
      round: false);
  static final curling = _wrap(
      '<circle cx="12" cy="9" r="5.5"/><circle cx="12" cy="9" r="2"/><path d="M8 20h8M12 15v5"/>');
  static final colorGrid = _wrap(
      '<rect x="4" y="4" width="7" height="7" rx="2"/><rect x="13" y="4" width="7" height="7" rx="2" fill="currentColor"/>'
      '<rect x="4" y="13" width="7" height="7" rx="2" fill="currentColor"/><rect x="13" y="13" width="7" height="7" rx="2"/>',
      round: false);
  static final bingo = _wrap(
      '<rect x="4" y="4" width="16" height="16" rx="3"/><path d="M9.3 4v16M14.7 4v16M4 9.3h16M4 14.7h16"/>',
      round: false);
  static final goal = _wrap(
      '<path d="M3 18V7h18v11"/><path d="M3 11h18M8 7v11M16 7v11"/><circle cx="12" cy="20" r="1.6" fill="currentColor"/>',
      join: true);
  static final people = _wrap(
      '<circle cx="9" cy="8" r="3.2"/><path d="M3.5 19c.8-3 3-4.5 5.5-4.5s4.7 1.5 5.5 4.5"/><circle cx="17" cy="9" r="2.4"/><path d="M16 14.6c2.2.1 3.8 1.5 4.5 4"/>');
  static final clock =
      _wrap('<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>');
  static final chevron = _wrap('<path d="M9 5l7 7-7 7"/>', sw: 2.2);
  static final volume = _wrap(
      '<path d="M4 10v4h4l5 4V6L8 10H4z"/><path d="M16 9a4 4 0 0 1 0 6"/>',
      join: true);

  @override
  Widget build(BuildContext context) => SvgPicture.string(
        svg,
        width: size,
        height: size,
        theme: SvgTheme(currentColor: color),
      );
}
