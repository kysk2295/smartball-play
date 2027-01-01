import 'package:flutter/material.dart';

import '../../game/rule.dart';
import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../look.dart';
import '../theme.dart';
import '../widgets.dart';

/// 13 기록 탭. 닉네임별로 볼 수 있다.
class RecordsTab extends StatefulWidget {
  const RecordsTab(
      {super.key, required this.onPick, this.demo, this.demoProfiles});
  final void Function(Rule rule) onPick;
  final RecordsSummary? demo;
  final List<Profile>? demoProfiles;

  @override
  State<RecordsTab> createState() => RecordsTabState();
}

class RecordsTabState extends State<RecordsTab> {
  RecordsSummary? _s;
  List<Profile> _profiles = const [];
  String? _profileId;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    if (widget.demo != null) {
      setState(() {
        _s = widget.demo;
        _profiles = widget.demoProfiles ?? const [];
        _profileId ??= _profiles.isEmpty ? null : _profiles.first.id;
      });
      return;
    }
    final ps = await app.profiles.list().catchError((_) => <Profile>[]);
    if (_profileId != null && !ps.any((p) => p.id == _profileId)) {
      _profileId = null;
    }
    RecordsSummary? s;
    try {
      s = await app.records.summary(profileId: _profileId);
    } catch (_) {}
    if (mounted) {
      setState(() {
        _profiles = ps;
        _s = s;
      });
    }
  }

  Future<void> _open(RecentGame g) async {
    var rule = g.rule;
    if (rule == null && g.gameRef.startsWith('mine:')) {
      final id = g.gameRef.substring(5);
      final mine = await app.games.mine().catchError((_) => <MyGame>[]);
      rule = mine.where((m) => m.id == id).firstOrNull?.rule;
    }
    if (rule == null) {
      final builtin = await app.catalog();
      rule = builtin.where((r) => 'catalog:${r.id}' == g.gameRef).firstOrNull ??
          builtin.where((r) => r.type == g.gameType).firstOrNull;
    }
    if (rule != null) widget.onPick(rule);
  }

  /// 최근 7일 요일별 판 수 (마지막이 오늘).
  /// 예시 화면은 고정 값, 실제는 최근 게임 목록에서 센다 (오늘은 정확한 판 수).
  (List<int>, bool) _week(RecordsSummary s) {
    if (widget.demo != null) {
      return ([2, 3, 0, 2, 1, 3, s.sessionsToday], false);
    }
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final days = List.filled(7, 0);
    var older = false;
    for (final g in s.recent) {
      final d = DateTime(g.at.year, g.at.month, g.at.day);
      final ago = today.difference(d).inDays;
      if (ago >= 1 && ago < 7) days[6 - ago]++;
      if (ago >= 7) older = true;
    }
    days[6] = s.sessionsToday;
    // 최근 목록이 꽉 찼고 7일 안이면 더 있을 수 있다
    final more = s.recent.length >= 10 && !older;
    return (days, more);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final who = _profiles.where((p) => p.id == _profileId).firstOrNull;
    return RefreshIndicator(
      onRefresh: reload,
      color: C.listen,
      backgroundColor: C.panel,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
            20, context.topPad(58), 20, context.bottomPad(110)),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: Text('기록', style: T.d(34, height: 1.15))),
              if (widget.demo != null)
                const Pill(
                  text: '예시 데이터',
                  fontSize: 12,
                  color: C.muted,
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
            ],
          ),
          if (_profiles.isNotEmpty) ...[
            const SizedBox(height: 16),
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.symmetric(vertical: 3),
                children: [
                  _chip(null, '모두'),
                  for (final p in _profiles) _chip(p, p.nickname),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (s == null)
            const SizedBox(height: 200)
          else ...[
            _summary(s, who),
            _header('최고 기록', who?.nickname ?? '모두'),
            if (s.bests.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text('게임을 하면 여기에 최고 기록이 쌓여요',
                    style: T.b(14, color: C.muted)),
              )
            else
              for (final (i, b) in s.bests.indexed)
                _bestRow(b, last: i == s.bests.length - 1),
            _header('최근에 한 게임', null),
            if (s.recent.isEmpty)
              Text('아직 한 게임이 없어요', style: T.b(14, color: C.muted))
            else
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  itemCount: s.recent.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, i) {
                    final g = s.recent[i];
                    final w = (MediaQuery.sizeOf(context).width - 40 - 10) / 2;
                    return Press(
                      onTap: () => _open(g),
                      child: SizedBox(
                        width: w,
                        child: Surface(
                          flat: true,
                          radius: 18,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Row(
                            children: [
                              GameIcon(g.gameType, size: 36, radius: 12),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(g.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: T.d(16)),
                                    const SizedBox(height: 2),
                                    Text(
                                      g.gameRef.startsWith('mine:')
                                          ? 'AI로 만든 게임 · ${g.players}명'
                                          : '${g.gameType.isVision ? '매트' : '공만으로'} · ${g.players}명',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: T.b(12, color: C.muted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }

  // 이번 주 카드: 큰 숫자 + 요일 막대 + 오늘 칸 두 개
  Widget _summary(RecordsSummary s, Profile? who) {
    final (days, more) = _week(s);
    final total = days.fold(0, (a, b) => a + b);
    final n = DateTime.now();
    final from = n.subtract(const Duration(days: 6));
    return Surface(
      padding: const EdgeInsets.all(18),
      tint: who == null ? null : C.profileColor(who.color),
      tintAt: const Alignment(-1.1, -1.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text('이번 주', style: T.b(13, color: C.muted))),
              Text('${from.month}.${from.day} – ${n.month}.${n.day}',
                  style: T.m(12, color: C.muted)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$total${more ? '+' : ''}',
                      style: T.m(44, height: 1)),
                  const SizedBox(height: 4),
                  Text('판 놀았어', style: T.b(13, color: C.muted)),
                ],
              ),
              const SizedBox(width: 18),
              Expanded(child: _WeekBars(days)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _mini('오늘 게임 종류', '${s.gameTypesToday}'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _mini('오늘 새 최고 기록', '${s.newBestsToday}',
                    gold: true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mini(String label, String v, {bool gold = false}) => Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        decoration: BoxDecoration(
          color: gold ? C.speak.withOpacity(0.08) : C.glass,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: gold ? C.speak.withOpacity(0.3) : C.line),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.b(12.5,
                      color: gold ? const Color(0xFFFFE08A) : C.muted)),
            ),
            Text(v, style: T.m(20, color: gold ? C.speak : C.text)),
          ],
        ),
      );

  Widget _header(String title, String? sub) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(title, style: T.d(21))),
            if (sub != null) Text(sub, style: T.b(13, color: C.muted)),
          ],
        ),
      );

  Widget _bestRow(BestRecord b, {required bool last}) {
    final (v, unit) = _split(b.metric.label);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border:
            last ? null : const Border(bottom: BorderSide(color: C.line)),
      ),
      child: Row(
        children: [
          GameIcon(b.gameType, size: 40, radius: 13, iconSize: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
                _profileId == null && _profiles.length > 1 && b.who.isNotEmpty
                    ? '${b.title} · ${b.who}'
                    : b.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.d(17)),
          ),
          if (b.newToday) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: C.speak,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text('새로',
                  style: T.b(11,
                      color: const Color(0xFF2A1D00),
                      weight: FontWeight.w600)),
            ),
          ],
          const SizedBox(width: 12),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: v, style: T.m(20)),
              if (unit.isNotEmpty) TextSpan(text: ' ', style: T.b(8)),
              monoMix(unit, 13, color: C.muted),
            ]),
          ),
        ],
      ),
    );
  }

  /// "10초 7번" → ("7", "번/10초"), "70점" → ("70", "점").
  static (String, String) _split(String label) {
    final m = RegExp(r'^(.*?)(\d+(?:\.\d+)?)(\D*)$').firstMatch(label);
    if (m == null) return (label, '');
    final pre = m.group(1)!.trim();
    final post = m.group(3)!.trim();
    return (m.group(2)!, pre.isEmpty ? post : '$post/$pre');
  }

  Widget _chip(Profile? p, String label) {
    final on = _profileId == p?.id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () {
          setState(() => _profileId = p?.id);
          reload();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 40,
          padding: EdgeInsets.fromLTRB(p == null ? 14 : 5, 0, 14, 0),
          decoration: BoxDecoration(
            color: on ? C.listen.withOpacity(0.12) : const Color(0x08FFFFFF),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
                color: on ? C.listen.withOpacity(0.6) : C.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (p != null) ...[
                Avatar(p.nickname, C.profileColor(p.color), size: 30),
                const SizedBox(width: 8),
              ],
              Text(label,
                  style: T.b(14,
                      weight: FontWeight.w500,
                      color: on ? C.text : C.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 요일 막대 7개. 오늘만 진한 파랑, 처음 그릴 때 아래에서 자란다.
class _WeekBars extends StatelessWidget {
  const _WeekBars(this.days);
  final List<int> days;

  static const _names = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  Widget build(BuildContext context) {
    final mx = days.fold(1, (a, b) => a > b ? a : b);
    final wd = DateTime.now().weekday; // 1=월
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var k = 0; k < 7; k++) ...[
            if (k > 0) const SizedBox(width: 6),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: (6 + days[k] / mx * 50) * t,
                    decoration: BoxDecoration(
                      color: k == 6 ? C.listen : C.listen.withOpacity(0.28),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(k == 6 ? '오늘' : _names[(wd + k) % 7],
                      maxLines: 1,
                      overflow: TextOverflow.visible,
                      softWrap: false,
                      style: T.b(9.5,
                          color: k == 6 ? C.text : C.faint, height: 1.2)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
