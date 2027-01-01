// 실제 서버로 한 바퀴: 닉네임 → 만들기 → 저장 → 한 판 결과 → 기록.
// 서버가 있을 때만 돈다:  SMARTBALL_LIVE_URL=http://127.0.0.1:8765 flutter test test/live_server_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartball_app/game/engine_factory.dart';
import 'package:smartball_app/game/session_report.dart';
import 'package:smartball_app/game/vision_game.dart';
import 'package:smartball_app/game/vision_scoring.dart';
import 'package:smartball_app/services/api_client.dart';
import 'package:smartball_app/services/remote_repos.dart';
import 'package:smartball_app/services/repos.dart';

import 'fakes.dart';

class _NoJudge implements VisionJudge {
  @override
  Future<JudgeResult> judge(List<int> jpeg, {required String mat, required String ball}) async =>
      const JudgeResult(ok: false);
}

void main() {
  final url = Platform.environment['SMARTBALL_LIVE_URL'];
  final device = 'live-${DateTime.now().millisecondsSinceEpoch}';
  ApiClient api() => ApiClient(url ?? '', deviceId: device);

  test('실제 서버 한 바퀴', () async {
    final store = MemoryStore();
    final profiles = SyncedProfilesRepo(api, store);
    final games = SyncedGamesRepo(api, store);
    final records = SyncedRecordsRepo(api, store, profiles: profiles);

    // 1. 처음: /v1/me 는 빈 기기
    final me0 = await api().me();
    expect(me0.profiles, isEmpty);
    final quota0 = me0.quotaLeft!;

    // 2. 이름 정하기
    final p = await profiles.add('하늘', 0);
    expect(isLocalId(p.id), isFalse);
    expect(() => profiles.add('하늘', 1), throwsA(isA<ProfileError>()));

    // 3. 말로 만들기 → 고치기 (오프라인 대체 규칙이어도 같은 API)
    final made = await api().generateRule('폭탄 돌리기 하자 우리 셋이야',
        players: 3, balls: 1, hasCamera: true, profileIds: [p.id]);
    expect(made.rule.type.code, 'BOMB_PASS');
    expect(made.quotaLeft, quota0 - 1);
    final edited = await api().editRule(made.rule, '더 빨리', hasCamera: true, profileId: p.id);
    expect(edited.quotaLeft, quota0 - 2);

    // 4. 저장 (같은 규칙은 같은 id)
    final id = await games.save(edited.rule, request: '더 빨리', source: 'edit');
    expect(await games.save(edited.rule), id);
    expect((await games.mine()).single.id, id);

    // 5. 한 판: 흔들기 10초, 3번 흔듦 → 결과 저장 → 새 기록
    final rule = ruleFor('shake-10s');
    final g = createEngine(rule, FakeOutput(), judge: _NoJudge());
    final ev = Ev();
    g.playerNames = [p.nickname];
    g.start(s(0));
    g.act('start', s(0));
    for (var i = 0; i < 3; i++) {
      g.onEvent('A', ev.shk(), s(1 + i));
    }
    g.tick(s(11));
    expect(g.finished, isTrue);
    final report = buildReport(g,
        startedAt: DateTime.now().subtract(const Duration(seconds: 12)),
        endedAt: DateTime.now(),
        profileIds: [p.id]);
    final saved = await records.add(report, rule: rule);
    expect(saved.bySlot[1]!.newBest, isTrue);
    // 같은 판을 다시 보내도 한 번만
    final again = await api().postJson('/sessions', report.toJson());
    expect(again['duplicate'], isTrue);

    // 6. 기록
    final sum = await records.summary(profileId: p.id);
    expect(sum.sessionsToday, 1);
    expect(sum.newBestsToday, 1);
    expect(sum.bests.single.metric.label, '10초 3번');
    expect(sum.bests.single.who, '하늘');
    expect(sum.recent.single.title, rule.title);

    // 7. 공 등록 · 카탈로그 · me
    await api().putBall('AA-BB-CC', bleName: 'SmartBall-A', fwVersion: '4.0.0', battery: 77);
    final cat = await api().catalog();
    expect(cat.rules.length, 10);
    expect((await api().catalog(etag: cat.etag)).notModified, isTrue);
    final me = await api().me();
    expect(me.profiles.single['nickname'], '하늘');
    expect(me.balls.single['chip_id'], 'AA-BB-CC');
    expect(me.quotaLeft, quota0 - 2);
  }, skip: url == null ? 'SMARTBALL_LIVE_URL 없음' : false);
}
