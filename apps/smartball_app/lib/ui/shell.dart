import 'package:flutter/material.dart';

import '../game/rule.dart';
import '../services/repos.dart';
import 'ball_stage.dart';
import 'home/home_tab.dart';
import 'home/voice_flow.dart';
import 'launch.dart';
import 'tabs/ball_tab.dart';
import 'tabs/games_tab.dart';
import 'tabs/records_tab.dart';
import 'theme.dart';
import 'widgets.dart';

/// 아래 탭 4개: 홈 · 게임 · 기록 · 공.
class AppShell extends StatefulWidget {
  const AppShell(
      {super.key, this.initialTab = 0, this.demoRecords, this.demoProfiles});
  final int initialTab;
  final RecordsSummary? demoRecords;
  final List<Profile>? demoProfiles;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _tab = widget.initialTab;
  final _records = GlobalKey<RecordsTabState>();
  final _ball = GlobalKey<BallTabState>();
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    goTabHook = _go;
    voiceFlow.addListener(_onFlow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      precacheBall(context);
    }
  }

  @override
  void dispose() {
    voiceFlow.removeListener(_onFlow);
    if (goTabHook == _go) goTabHook = null;
    super.dispose();
  }

  void _onFlow() => setState(() {});

  void _go(int i) {
    if (!mounted) return;
    setState(() => _tab = i);
    if (i == 2) _records.currentState?.reload();
    if (i == 3) _ball.currentState?.reload();
  }

  void _pick(Rule r) {
    voiceFlow.showRule(r);
    _go(0);
  }

  @override
  Widget build(BuildContext context) {
    final home = _tab == 0;
    final showTabs = !home || voiceFlow.phase == VoicePhase.idle;
    final tabs = BottomTabs(index: _tab, onTap: _go, translucent: home);
    return Scaffold(
      backgroundColor: C.bg,
      resizeToAvoidBottomInset: false,
      body: home
          ? Column(
              children: [
                Expanded(child: HomeTab(flow: voiceFlow, goTab: _go)),
                if (showTabs) tabs,
              ],
            )
          : Column(
              children: [
                Expanded(
                  child: IndexedStack(
                    index: _tab - 1,
                    children: [
                      GamesTab(onPick: _pick),
                      RecordsTab(
                          key: _records,
                          onPick: _pick,
                          demo: widget.demoRecords,
                          demoProfiles: widget.demoProfiles),
                      BallTab(key: _ball, demoProfiles: widget.demoProfiles),
                    ],
                  ),
                ),
                tabs,
              ],
            ),
    );
  }
}
