import 'package:flutter/material.dart';

import '../../game/rule.dart';
import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../look.dart';
import '../theme.dart';
import '../widgets.dart';

String builtinName(Rule r) => switch (r.type) {
      GameType.shakeCount => '흔들기 챌린지',
      _ => r.title,
    };

/// 인원 (카드의 사람 아이콘 옆).
String builtinSub(Rule r) => switch (r.type) {
      GameType.shakeCount => '1~2명',
      GameType.bombPass => '2명 이상',
      GameType.freeze => '2명',
      GameType.spinTop => '번갈아',
      GameType.eggDelivery => '이어달리기',
      GameType.targetRoll => '1명 이상',
      GameType.curling => '2명',
      GameType.colorCall => '1명 이상',
      GameType.bingo => '2명',
      GameType.goal => '1명 이상',
    };

/// 한 판 대략 시간 (카드의 시계 아이콘 옆).
String _time(GameType t) => switch (t) {
      GameType.shakeCount => '1분',
      GameType.bombPass => '3분',
      GameType.targetRoll || GameType.curling => '3분',
      GameType.bingo => '4분',
      _ => '2분',
    };

/// 12 게임 탭.
class GamesTab extends StatefulWidget {
  const GamesTab({super.key, required this.onPick});
  final void Function(Rule rule) onPick;

  @override
  State<GamesTab> createState() => _GamesTabState();
}

class _GamesTabState extends State<GamesTab> {
  int _filter = 0; // 전체 · 공만으로 · 매트로 · 내 게임
  List<Rule> _builtin = const [];
  List<MyGame> _mine = const [];

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final b = await app.catalog().catchError((_) => <Rule>[]);
    final m = app.demo
        ? <MyGame>[]
        : await app.games.mine().catchError((_) => <MyGame>[]);
    if (mounted) {
      setState(() {
        _builtin = b;
        _mine = m;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sensor = _builtin.where((r) => !r.isVision).toList();
    final vision = _builtin.where((r) => r.isVision).toList();
    final pick =
        _builtin.where((r) => r.type == GameType.bombPass).firstOrNull;
    final count = _filter == 3 ? '${_mine.length}개' : '${_builtin.length}가지';
    return RefreshIndicator(
      onRefresh: reload,
      color: C.listen,
      backgroundColor: C.panel,
      child: ListView(
        padding:
            EdgeInsets.fromLTRB(20, context.topPad(58), 20, context.bottomPad(110)),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: Text('게임', style: T.d(34, height: 1.15))),
              if (_builtin.isNotEmpty)
                Text(count, style: T.b(13, color: C.muted)),
            ],
          ),
          const SizedBox(height: 14),
          _Segments(
            labels: const ['전체', '공만으로', '매트로', '내 게임'],
            index: _filter,
            onTap: (i) {
              setState(() => _filter = i);
              if (i == 3) reload();
            },
          ),
          if (_filter == 0 && pick != null) ...[
            const SizedBox(height: 14),
            _featured(pick),
          ],
          if (_filter == 0 || _filter == 1) ...[
            _header('공만으로', '카메라 없이'),
            _grid([for (final r in sensor) _tile(r)]),
          ],
          if (_filter == 0 || _filter == 2) ...[
            _header('매트로', '카메라 + 인쇄 매트'),
            _grid([for (final r in vision) _tile(r)]),
          ],
          if (_filter == 0 && _mine.isNotEmpty || _filter == 3) ...[
            _header('내 게임', 'AI로 만든 게임'),
            if (_mine.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text('아직 만든 게임이 없어요.\n홈에서 공에게 말해 봐!',
                    textAlign: TextAlign.center,
                    style: T.b(14, color: C.muted, height: 1.6)),
              )
            else
              _grid([for (final g in _mine) _tile(g.rule, mine: g)]),
          ],
        ],
      ),
    );
  }

  // 오늘의 추천: 주황으로 물든 넓은 카드 + 오른쪽 공
  Widget _featured(Rule r) {
    final g = gameColor(r.type);
    return Press(
      onTap: () => widget.onPick(r),
      child: Surface(
        wash: g,
        tint: g,
        padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('오늘의 추천',
                      style: T.b(12, color: g, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(builtinName(r),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.d(24, height: 1.25)),
                  const SizedBox(height: 6),
                  MetaRow(people: '2~6명', time: _time(r.type)),
                ],
              ),
            ),
            const SizedBox(width: 14),
            SizedBox(
              width: 92,
              height: 92,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                            color: g.withOpacity(0.6),
                            blurRadius: 34,
                            spreadRadius: 10),
                      ],
                    ),
                  ),
                  // 공도 게임 색으로 살짝 물들인다
                  ColorFiltered(
                    colorFilter: ColorFilter.mode(
                        Color.lerp(Colors.white, g, 0.3)!, BlendMode.modulate),
                    child: Image.asset('assets/ball/ball.png',
                        width: 80, height: 80, fit: BoxFit.contain),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(String title, String sub) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(title, style: T.d(21))),
            Text(sub, style: T.b(13, color: C.muted)),
          ],
        ),
      );

  Widget _grid(List<Widget> tiles) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      rows.add(Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tiles[i]),
              const SizedBox(width: 12),
              Expanded(
                  child:
                      i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
            ],
          ),
        ),
      ));
    }
    return Column(children: rows);
  }

  Widget _tile(Rule r, {MyGame? mine}) {
    return Press(
      onTap: () => widget.onPick(r),
      child: GestureDetector(
        onLongPress: mine == null ? null : () => _confirmDelete(mine),
        child: Surface(
          tint: gameColor(r.type),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GameIcon(r.type),
              const SizedBox(height: 12),
              Text(mine != null ? r.title : builtinName(r),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.d(19, height: 1.2)),
              const SizedBox(height: 8),
              if (mine != null)
                MetaRow(
                    people: '${r.players.count}명',
                    time: mine.played > 0
                        ? '${mine.played}번 함'
                        : r.type.label)
              else
                MetaRow(people: builtinSub(r), time: _time(r.type)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(MyGame g) async {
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
              Text('“${g.rule.title}” 지울까?',
                  style: T.d(22), textAlign: TextAlign.center),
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
    if (ok == true) {
      await app.games.delete(g.id);
      await reload();
    }
  }
}

/// 미끄러지는 판이 있는 탭 고르기.
class _Segments extends StatelessWidget {
  const _Segments(
      {required this.labels, required this.index, required this.onTap});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: C.glass,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: C.line),
        ),
        child: SizedBox(
          height: 36,
          child: Stack(
            children: [
              AnimatedAlign(
                duration: const Duration(milliseconds: 280),
                curve: const Cubic(0.3, 1.2, 0.5, 1),
                alignment:
                    Alignment(-1 + 2 * index / (labels.length - 1), 0),
                child: FractionallySizedBox(
                  widthFactor: 1 / labels.length,
                  heightFactor: 1,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF2A3042), Color(0xFF222736)],
                      ),
                      border: const Border(
                          top: BorderSide(color: Color(0x14FFFFFF))),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x4D000000),
                            blurRadius: 10,
                            offset: Offset(0, 4)),
                      ],
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onTap(i),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: T.b(14,
                                weight: FontWeight.w500,
                                color: i == index ? C.text : C.muted),
                            child: Text(labels[i]),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
}
