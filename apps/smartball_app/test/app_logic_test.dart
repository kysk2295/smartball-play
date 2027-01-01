import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartball_app/game/mat.dart';
import 'package:smartball_app/game/rule_changes.dart';
import 'package:smartball_app/game/sensor_games.dart';
import 'package:smartball_app/game/session_report.dart';
import 'package:smartball_app/game/vision_game.dart';
import 'package:smartball_app/game/vision_led.dart';
import 'package:smartball_app/game/vision_scoring.dart';
import 'package:smartball_app/protocol/messages.dart';
import 'package:smartball_app/services/api_client.dart';
import 'package:smartball_app/services/repos.dart';
import 'package:smartball_app/ui/home/voice_flow.dart';
import 'package:smartball_app/ui/play/play_views.dart';
import 'package:smartball_app/ui/play/result_view.dart';

import 'fakes.dart';

class _NoJudge implements VisionJudge {
  @override
  Future<JudgeResult> judge(List<int> jpeg, {required String mat, required String ball}) async =>
      const JudgeResult(ok: false);
}

void main() {
  group('최고 기록 metric', () {
    test('흔들기: 사람별 가장 많이 흔든 횟수, 키에 시간', () {
      final out = FakeOutput();
      final g = ShakeCountEngine(ruleFor('shake-10s'), out);
      final ev = Ev();
      g.start(s(0));
      g.act('start', s(0));
      for (var i = 0; i < 3; i++) {
        g.onEvent('A', ev.shk(), s(1 + i));
      }
      g.tick(s(11));
      expect(g.finished, isTrue);
      final m = metricFor(g, 0)!;
      expect(m.key, 'shakes_in_10s');
      expect(m.value, 3);
      expect(m.higherIsBetter, isTrue);
      expect(m.label, '10초 3번');
    });

    test('폭탄 돌리기는 기록 없음, 결과·닉네임·game_ref', () {
      final g = BombPassEngine(ruleFor('bomb-pass'), FakeOutput());
      g.playerNames = ['하늘', '도윤'];
      var now = s(0);
      g.start(now);
      for (var r = 0; r < 3; r++) {
        g.act('start', now);
        now += s(61);
        g.tick(now);
        g.act('pick:1', now);
      }
      final rep = buildReport(g,
          startedAt: DateTime(2026, 11, 9, 21),
          endedAt: DateTime(2026, 11, 9, 21, 3),
          myGameId: 'abc',
          profileIds: ['p1', 'p2']);
      expect(rep.gameRef, 'mine:abc');
      expect(rep.players.map((p) => p.name), ['하늘', '도윤']);
      expect(rep.players[0].won, isTrue);
      expect(rep.players[1].won, isFalse);
      expect(rep.players.every((p) => p.metric == null), isTrue);
      final j = rep.toJson();
      expect(j['game_type'], 'BOMB_PASS');
      expect((j['players'] as List).first['profile_id'], 'p1');
      expect(RegExp(r'^[0-9a-f-]{36}$').hasMatch(rep.id), isTrue);
    });

    test('타깃 굴리기 점수 · 컬링은 가까울수록', () {
      final g = VisionGameEngine(ruleFor('target-roll'), FakeOutput(), _NoJudge());
      g.start(s(0));
      g.act('stopped', s(1));
      g.applyJudge(const JudgeResult(ok: true, zone: 'ring_1'));
      expect(metricFor(g, 0)!.value, 30);

      final c = VisionGameEngine(ruleFor('curling'), FakeOutput(), _NoJudge());
      c.start(s(0));
      c.act('stopped', s(1));
      c.applyJudge(const JudgeResult(ok: true, zone: 'ring_2', x: 400, y: 380));
      final m = metricFor(c, 0)!;
      expect(m.key, 'closest_mm');
      expect(m.value, 80);
      expect(m.higherIsBetter, isFalse);
      expect(m.beats(90), isTrue);
    });
  });

  group('기기 저장소', () {
    test('내 게임: 같은 규칙은 같은 id, 지우기·한 횟수', () async {
      final repo = LocalGamesRepo(MemoryStore());
      final r = ruleFor('bomb-pass');
      final id = await repo.save(r, request: '폭탄');
      final j = gameJson('bomb-pass')..['id'] = 'other-id';
      final id2 = await repo.save(ruleFor('bomb-pass'));
      expect(id2, id);
      expect(canonicalRule(j), canonicalRule(r.json)); // id는 비교에서 뺌
      await repo.markPlayed(id);
      expect((await repo.mine()).single.played, 1);
      final other = await repo.save(ruleFor('bomb-pass', rounds: 2));
      expect(other, isNot(id));
      await repo.delete(id);
      expect((await repo.mine()).map((g) => g.id), [other]);
    });

    SessionReport shake(String id, int count, {String profile = 'p1', DateTime? at}) =>
        SessionReport(
          id: id,
          gameRef: 'catalog:shake-10s',
          title: '10초 흔들기',
          gameType: ruleFor('shake-10s').type,
          mode: 'SENSOR',
          startedAt: at ?? DateTime.now(),
          endedAt: at ?? DateTime.now(),
          rounds: 1,
          players: [
            PlayerResult(1, '하늘', 1, true,
                profileId: profile, metric: Metric('shakes_in_10s', count, '번', true)),
          ],
        );

    test('기록: 닉네임별 새 기록 판정, 같은 id는 한 번만', () async {
      final repo = LocalRecordsRepo(MemoryStore());
      expect((await repo.add(shake('a', 5))).anyNewBest, isTrue); // 첫 기록
      expect((await repo.add(shake('b', 4))).anyNewBest, isFalse);
      final r = await repo.add(shake('c', 7));
      expect(r.anyNewBest, isTrue);
      expect(r.bySlot[1]!.previousBest, 5);
      // 다른 닉네임은 따로
      expect((await repo.add(shake('d', 2, profile: 'p2'))).anyNewBest, isTrue);
      // 같은 id 다시 보내면 무시
      expect((await repo.add(shake('c', 7))).bySlot, isEmpty);

      final all = await repo.summary();
      expect(all.sessionsToday, 4);
      expect(all.gameTypesToday, 1);
      expect(all.bests.single.metric.value, 7);
      expect(all.bests.single.metric.label, '10초 7번');
      final p2 = await repo.summary(profileId: 'p2');
      expect(p2.bests.single.metric.value, 2);
      expect(p2.sessionsToday, 1);
    });

    test('기록: 어제 판은 오늘에 안 셈', () async {
      final repo = LocalRecordsRepo(MemoryStore());
      final now = DateTime(2026, 11, 9, 20);
      await repo.add(shake('y', 3, at: DateTime(2026, 11, 8, 20)));
      await repo.add(shake('t', 4, at: DateTime(2026, 11, 9, 9)));
      final s = await repo.summary(now: now);
      expect(s.sessionsToday, 1);
      expect(s.recent.length, 2);
      expect(s.recent.first.title, '10초 흔들기');
    });

    test('닉네임: 최대 6개, 같은 이름 금지, 10글자', () async {
      final repo = LocalProfilesRepo(MemoryStore());
      final p = await repo.add('하늘', 0);
      expect(() => repo.add('하늘', 1), throwsA(isA<ProfileError>()));
      expect(() => repo.add('', 1), throwsA(isA<ProfileError>()));
      expect(() => repo.add('가나다라마바사아자차카', 1), throwsA(isA<ProfileError>()));
      for (var i = 0; i < 5; i++) {
        await repo.add('친구$i', i);
      }
      expect(() => repo.add('한명더', 0), throwsA(isA<ProfileError>()));
      final renamed = await repo.update(p.id, nickname: '하늘이', color: 3);
      expect(renamed.nickname, '하늘이');
      expect(renamed.color, 3);
      await repo.delete(p.id);
      expect((await repo.list()).length, 5);
    });
  });

  test('AI가 바꾼 것 칩', () {
    final after = ruleFor('bomb-pass',
        params: {'fuse_min_s': 15, 'fuse_max_s': 25}, players: {'count': 3});
    final chips = changeChips(
      RuleChange.listFromJson([
        {'field': 'params.fuse_max_s', 'from': 40, 'to': 25},
        {'field': 'params.fuse_min_s', 'from': 15, 'to': 15},
        {'field': 'players.count', 'from': 2, 'to': 3},
        {'field': 'texts.intro', 'from': 'a', 'to': 'b'},
        {'field': 'texts.win', 'from': 'a', 'to': 'b'},
        {'nope': 1},
      ]),
      after,
    );
    expect(chips, ['시간 15~25초', '인원 3명', '이야기 바꿈']);
    expect(ruleBullets(after)[1], '15~25초 사이 언젠가 “펑!”');
  });

  group('AR 호모그래피', () {
    test('네 점으로 풀면 그 점들과 가운데가 맞음', () {
      final h = Homography.solve(
        const [(60, 60), (740, 60), (740, 540), (60, 540)],
        const [(192.5, 1057.3), (976.2, 1057.3), (1114.3, 1560.0), (57.0, 1560.0)],
      );
      final (u, v) = h.apply(740, 540)!;
      expect(u, closeTo(1114.3, 0.01));
      expect(v, closeTo(1560.0, 0.01));
      // 원근: 매트 가운데는 화면에서 위쪽(먼 쪽)으로 치우친다
      final (_, cy) = h.apply(400, 300)!;
      expect(cy, lessThan((1057.3 + 1560) / 2));
    });

    test('화면 배율과 이동을 합친 H', () {
      const h = Homography([2, 0, 10, 0, 2, 20, 0, 0, 1]);
      final g = h.thenScale(0.5, 0.5, 3, 4);
      final (u, v) = g.apply(5, 5)!;
      expect(u, (2 * 5 + 10) * 0.5 + 3);
      expect(v, (2 * 5 + 20) * 0.5 + 4);
      final fit = coverFit(480, 640, 402, 874);
      expect(fit.scale, closeTo(874 / 640, 1e-9));
      expect(fit.dy, 0);
    });

    test('/vision/track 응답 읽기', () {
      final r = TrackResult.fromJson(jsonDecode('''
        {"ok": true, "markers_found": [0,1,2,3],
         "H": [[1,0,0],[0,1,0],[0,0,1]],
         "ball": {"x_mm": 412.3, "y_mm": 288.0, "u": 301.5, "v": 422.0, "confidence": 0.8},
         "ms": 18}''') as Map<String, dynamic>);
      expect(r.markers, [0, 1, 2, 3]);
      expect(r.h!.apply(3, 4), (3.0, 4.0));
      expect(r.ball!.x, 412.3);
      final bad = TrackResult.fromJson({'ok': false, 'markers_found': [0, 1], 'H': null, 'ball': null});
      expect(bad.h, isNull);
      expect(bad.ball, isNull);
    });

    test('매트 칸 정의와 공 꼬리', () {
      final m = MatDef.fromJson(jsonDecode(
              '{"id":"t","size_mm":[800,600],"zones":[{"id":"ring_1","shape":"circle","center_mm":[400,300],"radius_mm":60},'
              '{"id":"cell_1","shape":"rect","rect_mm":[130,30,180,180],"label":"1"}],'
              '"markers":{"items":[{"id":0,"center_mm":[60,60]}]}}')
          as Map<String, dynamic>);
      expect((m.zone('ring_1') as CircleZone).r, 60);
      expect((m.zone('cell_1') as RectZone).center, (220.0, 120.0));
      expect(m.markers[0], (60.0, 60.0));
      final t = BallTrail(max: 3, minStepMm: 5);
      t
        ..add(0, 0)
        ..add(1, 1) // 너무 가까움
        ..add(10, 0)
        ..add(20, 0)
        ..add(30, 0);
      expect(t.points, [(10.0, 0.0), (20.0, 0.0), (30.0, 0.0)]);
    });
  });

  test('비전 라운드 동안 CAPTURE 유지', () {
    fakeAsync((async) {
      final sent = <String>[];
      final k = CaptureKeeper((s, c) => sent.add('$s:${c.body}'),
          delay: const Duration(milliseconds: 1500));
      k.start(['A']);
      expect(sent, ['A:PAT,CAPTURE']);
      k.onSent('A', const PatCommand(BallPattern.tick)); // 진동만 → 그대로
      async.elapse(const Duration(seconds: 2));
      expect(sent.length, 1);
      k.onSent('A', const PatCommand(BallPattern.ok)); // 초록 → 1.5초 뒤 다시 자홍
      async.elapse(const Duration(milliseconds: 1400));
      expect(sent.length, 1);
      async.elapse(const Duration(milliseconds: 200));
      expect(sent.last, 'A:PAT,CAPTURE');
      k.stop();
      k.onSent('A', const PatCommand(BallPattern.fail));
      async.elapse(const Duration(seconds: 3));
      expect(sent.length, 2);
    });
  });

  test('화면 글 도우미', () {
    expect(objectParticle('공룡 알'), '공룡 알을');
    expect(objectParticle('폭탄 돌리기'), '폭탄 돌리기를');
    expect(bombNoun('공룡 알 폭탄'), '공룡 알');
    expect(bombNoun('폭탄 돌리기'), '폭탄');
    expect(rankPlayers([3, 0, 3]), [(1, 0), (1, 2), (3, 1)]);
    expect(VoiceFlow.guessPlayers('폭탄 돌리기 하자 우리 셋이야'), 3);
    expect(VoiceFlow.guessPlayers('넷이서'), 4);
    expect(VoiceFlow.guessPlayers('과녁 맞히기'), 2);
  });

  test('서버 요청에 X-Device-Id, /rules/edit 응답 읽기', () async {
    final seen = <http.BaseRequest>[];
    final client = MockClient((req) async {
      seen.add(req);
      final rule = gameJson('bomb-pass');
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'rule': rule,
            'explain': '바꿨어요',
            'changes': [
              {'field': 'players.count', 'from': 2, 'to': 3}
            ],
            'source': 'ai',
          })),
          200,
          headers: {'content-type': 'application/json'});
    });
    final api = ApiClient('192.168.0.2:8000/', deviceId: 'dev-1', client: client);
    expect(api.base, 'http://192.168.0.2:8000');
    final made = await api.editRule(ruleFor('bomb-pass'), '셋이서', hasCamera: true);
    expect(made.changes.single.field, 'players.count');
    expect(seen.single.headers['X-Device-Id'], 'dev-1');
    expect(seen.single.url.path, '/v1/rules/edit');
  });

  test('hasInternet: Apple 확인 주소가 Success일 때만 참', () async {
    Future<bool> ask(Future<http.Response> Function() answer) =>
        hasInternet(client: MockClient((_) => answer()));
    expect(await ask(() async => http.Response('<BODY>Success</BODY>', 200)),
        isTrue);
    expect(await ask(() async => http.Response('카페 Wi-Fi 로그인', 200,
            headers: {'content-type': 'text/html; charset=utf-8'})),
        isFalse);
    expect(await ask(() async => throw http.ClientException('no route')),
        isFalse);
  });

  test('서버에 못 닿으면 OfflineException', () async {
    final api = ApiClient('http://x',
        client: MockClient((_) async => throw http.ClientException('no route')));
    expect(() => api.generateRule('폭탄', players: 2, balls: 1, hasCamera: true),
        throwsA(isA<OfflineException>()));
  });
}
