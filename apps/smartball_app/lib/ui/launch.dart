import 'dart:async';

import 'package:flutter/material.dart';

import '../game/rule.dart';
import '../services/app_state.dart';
import '../services/remote_repos.dart';
import '../services/repos.dart';
import 'ar/ar_screen.dart';
import 'play/play_screen.dart';
import 'profiles/who_plays.dart';
import 'theme.dart';
import 'widgets.dart';

/// 이번 게임의 사람 자리 수.
int seatsFor(Rule r) => r.players.turns == Turns.simultaneous
    ? (r.players.count < r.players.balls ? r.players.count : r.players.balls)
    : r.players.count;

/// 탭 껍데기가 공 탭으로 가게 (launch에서 쓰려고).
void Function(int tab)? goTabHook;

/// 게임 시작: 공 확인 → 누가 놀아? → 플레이 화면.
Future<void> launchGame(BuildContext context, Rule rule,
    {String? savedId}) async {
  app.speech.stop();
  if (!await _ensureBalls(context, rule)) return;
  if (!context.mounted) return;

  var players = <Profile>[];
  // 게임 시작은 기다리지 않게: 서버와 맞춘 캐시를 쓰고, 맞추기는 뒤에서
  final repo = app.profiles;
  final profiles = repo is SyncedProfilesRepo
      ? await repo.cache.list().catchError((_) => <Profile>[])
      : await repo.list().catchError((_) => <Profile>[]);
  if (repo is SyncedProfilesRepo) {
    unawaited(repo.list().then((_) {}, onError: (_) {}));
  }
  if (!context.mounted) return;
  if (profiles.isNotEmpty) {
    final picked = await showModalBottomSheet<List<Profile>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xB3000000),
      builder: (ctx) => WhoPlaysView(
        profiles: profiles,
        need: seatsFor(rule),
        title: rule.title,
        initial: _lastPicked,
        onDone: (ps) => Navigator.pop(ctx, ps),
      ),
    );
    if (picked == null || !context.mounted) return;
    players = picked;
    _lastPicked = [for (final p in picked) p.id];
  }

  final route = MaterialPageRoute<void>(
    builder: (_) => rule.isVision
        ? ArScreen(rule: rule, players: players, savedId: savedId)
        : PlayScreen(rule: rule, players: players, savedId: savedId),
  );
  unawaited(Navigator.of(context).push(route));
}

List<String> _lastPicked = const [];

Future<bool> _ensureBalls(BuildContext context, Rule rule) async {
  final need = rule.players.balls;
  bool ok() => need == 1
      ? app.balls.connected.isNotEmpty
      : app.balls.link('A')?.state.name == 'connected' &&
          app.balls.link('B')?.state.name == 'connected';
  if (ok()) return true;
  if (app.settings.virtualBall) {
    for (final s in need == 2 ? ['A', 'B'] : ['A']) {
      if (app.balls.link(s)?.state.name != 'connected') {
        await app.balls.addVirtual(s);
      }
    }
    return ok();
  }
  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      padding: EdgeInsets.fromLTRB(20, 22, 20, ctx.bottomPad(30)),
      decoration: const BoxDecoration(
        color: C.panel,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: C.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(need == 2 ? '공 두 개가 필요해요' : '공이 아직 없어요', style: T.d(26)),
          const SizedBox(height: 6),
          Text(
              need == 2
                  ? '공 A와 공 B를 연결하거나 가상 공으로 해 봐요'
                  : '공을 흔들어 연결하거나, 가상 공으로 먼저 해 봐요',
              style: T.b(14, color: C.muted, height: 1.5)),
          const SizedBox(height: 18),
          BigButton(
            label: '공 연결하러 가기',
            color: C.text,
            textColor: C.bg,
            height: 56,
            fontSize: 20,
            onTap: () => Navigator.pop(ctx, 'connect'),
          ),
          const SizedBox(height: 10),
          GhostButton(
              label: '가상 공으로 해 보기', onTap: () => Navigator.pop(ctx, 'virtual')),
        ],
      ),
    ),
  );
  if (choice == 'virtual') {
    for (final s in need == 2 ? ['A', 'B'] : ['A']) {
      if (app.balls.link(s)?.state.name != 'connected') {
        await app.balls.addVirtual(s);
      }
    }
    return ok();
  }
  if (choice == 'connect') goTabHook?.call(3);
  return false;
}
