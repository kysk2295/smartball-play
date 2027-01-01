// 서버(/v1) 저장소: 가짜 HTTP 서버로 시험한다. 오프라인 대체·대기열·같은 판 다시 보내기 포함.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartball_app/game/rule.dart';
import 'package:smartball_app/game/session_report.dart';
import 'package:smartball_app/services/api_client.dart';
import 'package:smartball_app/services/remote_repos.dart';
import 'package:smartball_app/services/repos.dart';

import 'fakes.dart';

/// 아주 작은 /v1 서버 흉내.
class FakeV1 {
  bool online = true;
  final requests = <http.Request>[];
  final profiles = <Map<String, dynamic>>[];
  final games = <Map<String, dynamic>>[];
  final sessions = <String, Map<String, dynamic>>{};
  final bests = <String, num>{}; // profile|type|key → value
  final balls = <String, Map<String, dynamic>>{};
  int _n = 0;
  String _id() => 'srv${++_n}';

  late final client = MockClient((req) async {
    if (!online) throw http.ClientException('offline');
    requests.add(req);
    if (req.headers['X-Device-Id'] != 'dev-1') return _r(400, {'ok': false, 'error': 'NO_DEVICE_ID'});
    final path = req.url.path;
    final body = req.body.isEmpty ? null : jsonDecode(req.body);
    final m = req.method;
    if (path == '/v1/me') {
      return _r(200, {'ok': true, 'device_id': 'dev-1', 'profiles': profiles, 'balls': balls.values.toList(),
        'ai': {'quota_left': 49, 'daily_limit': 50}, 'quota_left': 49});
    }
    if (path == '/v1/profiles' && m == 'GET') return _r(200, {'ok': true, 'profiles': profiles});
    if (path == '/v1/profiles' && m == 'POST') {
      final nick = body['nickname'] as String;
      if (profiles.any((p) => p['nickname'] == nick)) {
        return _r(409, {'ok': false, 'error': 'NICKNAME_TAKEN', 'hint': '이미 있는 이름이에요. 다른 이름을 골라 줘요.'});
      }
      final p = {'id': _id(), 'nickname': nick, 'color': body['color']};
      profiles.add(p);
      return _r(201, {'ok': true, 'profile': p});
    }
    if (path.startsWith('/v1/profiles/')) {
      final id = path.split('/').last;
      final p = profiles.where((p) => p['id'] == id).firstOrNull;
      if (p == null) return _r(404, {'ok': false, 'error': 'PROFILE_NOT_FOUND'});
      if (m == 'PATCH') {
        p.addAll(Map<String, dynamic>.from(body as Map));
        return _r(200, {'ok': true, 'profile': p});
      }
      profiles.remove(p);
      return _r(200, {'ok': true, 'deleted': id});
    }
    if (path == '/v1/games' && m == 'GET') return _r(200, {'ok': true, 'games': games});
    if (path == '/v1/games' && m == 'POST') {
      final rule = body['rule'] as Map;
      final same = games.where((g) => canonicalRule(Map<String, dynamic>.from(g['rule'] as Map)) ==
          canonicalRule(Map<String, dynamic>.from(rule))).firstOrNull;
      if (same != null) return _r(200, {'ok': true, 'created': false, 'game': same});
      final g = {'id': _id(), 'rule': rule, 'title': rule['title'], 'source': body['source'],
        'request_text': body['request_text'], 'created_at': '2026-11-09T12:00:00Z'};
      games.add(g);
      return _r(201, {'ok': true, 'created': true, 'game': g});
    }
    if (path.startsWith('/v1/games/') && m == 'DELETE') {
      games.removeWhere((g) => g['id'] == path.split('/').last);
      return _r(200, {'ok': true});
    }
    if (path == '/v1/sessions' && m == 'POST') {
      final id = body['id'] as String;
      if ((body['players'] as List).isEmpty) return _r(400, {'ok': false, 'error': 'VALIDATION'});
      if (sessions.containsKey(id)) {
        return _r(200, {...sessions[id]!['answer'] as Map, 'duplicate': true});
      }
      final ps = [];
      for (final p in body['players'] as List) {
        final metric = p['metric'];
        var nb = false;
        num? prev;
        if (metric != null && p['profile_id'] != null) {
          final k = '${p['profile_id']}|${body['game_type']}|${metric['key']}';
          prev = bests[k];
          final v = metric['value'] as num;
          nb = prev == null || (metric['higher_is_better'] == false ? v < prev : v > prev);
          if (nb) bests[k] = v;
        }
        ps.add({'slot': p['slot'], 'new_best': nb, 'previous_best': prev});
      }
      final answer = {'ok': true, 'id': id, 'duplicate': false, 'players': ps};
      sessions[id] = {'body': body, 'answer': answer};
      return _r(200, answer);
    }
    if (path == '/v1/records') {
      final pid = req.url.queryParameters['profile_id'];
      final list = [
        for (final s in sessions.values)
          if (pid == null || (s['body']['players'] as List).any((p) => p['profile_id'] == pid))
            {...s['body'] as Map, 'played_at': s['body']['ended_at']}
      ];
      return _r(200, {
        'ok': true,
        'today': {'games': list.length, 'wins': 0, 'new_bests': 1, 'sessions': list},
        'bests': [
          for (final e in bests.entries)
            if (pid == null || e.key.startsWith('$pid|'))
              {
                'profile_id': e.key.split('|')[0], 'nickname': '하늘', 'game_type': e.key.split('|')[1],
                'metric_key': e.key.split('|')[2], 'value': e.value, 'unit': '번',
                'higher_is_better': true, 'at': DateTime.now().toUtc().toIso8601String(),
              }
        ],
        'recent': list.reversed.toList(),
        'board': {'games': []},
      });
    }
    if (path.startsWith('/v1/balls/') && m == 'PUT') {
      final chip = Uri.decodeComponent(path.substring('/v1/balls/'.length));
      final created = !balls.containsKey(chip);
      balls[chip] = {'id': 'b-$chip', 'chip_id': chip, ...Map<String, dynamic>.from(body as Map)};
      return _r(created ? 201 : 200, {'ok': true, 'ball': balls[chip], 'created': created});
    }
    if (path == '/v1/catalog') {
      const etag = '"abc"';
      if (req.headers['If-None-Match'] == etag) return http.Response('', 304, headers: {'etag': etag});
      return _r(200, {
        'ok': true,
        'games': [
          {'id': 'bomb-pass', 'sort': 2, 'rule': gameJson('bomb-pass')},
          {'id': 'shake-10s', 'sort': 1, 'rule': gameJson('shake-10s')},
          {'id': 'future', 'sort': 3, 'rule': {'schema': 'x'}},
        ]
      }, headers: {'etag': etag});
    }
    return _r(404, {'ok': false, 'error': 'NOT_FOUND'});
  });

  static http.Response _r(int status, Object body, {Map<String, String> headers = const {}}) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status,
          headers: {'content-type': 'application/json', ...headers});

  ApiClient api() => ApiClient('http://fake', deviceId: 'dev-1', client: client);
}

SessionReport shakeReport(String id, int count, {String? profileId}) => SessionReport(
      id: id,
      gameRef: 'catalog:shake-10s',
      title: '10초 흔들기',
      gameType: GameType.shakeCount,
      mode: 'SENSOR',
      startedAt: DateTime.now(),
      endedAt: DateTime.now(),
      rounds: 1,
      players: [
        PlayerResult(1, '하늘', 1, true,
            profileId: profileId, metric: Metric('shakes_in_10s', count, '번', true)),
      ],
    );

void main() {
  test('모든 요청이 /v1, X-Device-Id, X-App-Version', () async {
    final s = FakeV1();
    final me = await s.api().me();
    expect(me.quotaLeft, 49);
    expect(me.dailyLimit, 50);
    expect(s.requests.single.url.path, '/v1/me');
    expect(s.requests.single.headers['X-App-Version'], isNotEmpty);
    expect(s.api().matPdf('goal').toString(), 'http://fake/v1/mats/goal.pdf');
  });

  test('카탈로그: sort 순서, 못 읽는 규칙은 건너뜀, ETag면 304', () async {
    final s = FakeV1();
    final r = await s.api().catalog();
    expect(r.rules.map((x) => x.id), ['shake-10s', 'bomb-pass']);
    expect(r.etag, '"abc"');
    expect((await s.api().catalog(etag: '"abc"')).notModified, isTrue);
  });

  test('공 등록 PUT /v1/balls/<chip_id>', () async {
    final s = FakeV1();
    final b = await s.api().putBall('AA:BB', bleName: 'SmartBall-A', fwVersion: '4.0.0', battery: 80);
    expect(b['chip_id'], 'AA:BB');
    expect(s.balls['AA:BB']!['fw_version'], '4.0.0');
    expect(s.requests.single.method, 'PUT');
  });

  group('닉네임', () {
    test('서버에 만들고·바꾸고·지우기, 색은 이름으로', () async {
      final s = FakeV1();
      final repo = SyncedProfilesRepo(s.api, MemoryStore());
      final p = await repo.add('하늘', 1);
      expect(p.id, 'srv1');
      expect(s.profiles.single['color'], 'orange');
      expect((await repo.list()).single.color, 1);
      expect(() => repo.add('하늘', 0), throwsA(isA<ProfileError>()));
      final q = await repo.update(p.id, nickname: '하늘이', color: 3);
      expect(q.nickname, '하늘이');
      expect(s.profiles.single['color'], 'violet');
      await repo.delete(p.id);
      expect(s.profiles, isEmpty);
      expect(await repo.list(), isEmpty);
    });

    test('오프라인이면 기기에 만들고, 다시 닿으면 서버로 올라감', () async {
      final s = FakeV1()..online = false;
      final store = MemoryStore();
      final repo = SyncedProfilesRepo(s.api, store);
      final p = await repo.add('도윤', 2);
      expect(isLocalId(p.id), isTrue);
      expect((await repo.list()).single.nickname, '도윤'); // 캐시
      expect(() => repo.update(p.id, nickname: '도윤이'), returnsNormally);
      s.online = true;
      final ps = await repo.list();
      expect(ps.single.id, 'srv1');
      expect(await repo.resolve(p.id), 'srv1');
    });
  });

  group('내 게임', () {
    test('저장하면 서버 id, 같은 규칙은 같은 id, 지우기', () async {
      final s = FakeV1();
      final repo = SyncedGamesRepo(s.api, MemoryStore());
      final id = await repo.save(ruleFor('bomb-pass'), request: '폭탄', source: 'ai');
      expect(await repo.save(ruleFor('bomb-pass')), id);
      final mine = await repo.mine();
      expect(mine.single.id, id);
      expect(mine.single.request, '폭탄');
      await repo.delete(id);
      expect(await repo.mine(), isEmpty);
    });

    test('오프라인 저장은 기기에, 다시 닿으면 서버로', () async {
      final s = FakeV1();
      final repo = SyncedGamesRepo(s.api, MemoryStore());
      await repo.save(ruleFor('freeze'));
      await repo.mine(); // 서버 목록 캐시
      s.online = false;
      final localId = await repo.save(ruleFor('bomb-pass'));
      final offline = await repo.mine();
      expect(offline.map((g) => g.id), containsAll([localId, 'srv1']));
      s.online = true;
      final online = await repo.mine();
      expect(online.length, 2);
      expect(s.games.length, 2);
      expect(await repo.pending.mine(), isEmpty);
    });
  });

  group('기록', () {
    test('서버가 새 기록을 판정, 같은 판 다시 보내도 한 번', () async {
      final s = FakeV1();
      final repo = SyncedRecordsRepo(s.api, MemoryStore());
      final a = await repo.add(shakeReport('s-1', 5, profileId: 'p1'));
      expect(a.anyNewBest, isTrue);
      final b = await repo.add(shakeReport('s-2', 3, profileId: 'p1'));
      expect(b.anyNewBest, isFalse);
      expect(b.bySlot[1]!.previousBest, 5);
      await repo.add(shakeReport('s-2', 3, profileId: 'p1'));
      expect(s.sessions.length, 2);
      final sent = jsonDecode(s.requests.last.body) as Map;
      expect(sent['id'], 's-2');
      expect(sent['app_version'], isNotNull);
      final sum = await repo.summary();
      expect(sum.sessionsToday, 2);
      expect(sum.bests.single.metric.label, '10초 5번');
      expect(sum.bests.single.who, '하늘');
      expect(sum.recent.first.gameRef, 'catalog:shake-10s');
    });

    test('오프라인 판은 대기열 → 서버가 돌아오면 순서대로, 기기 기록으로 대체', () async {
      final s = FakeV1()..online = false;
      final store = MemoryStore();
      final profiles = SyncedProfilesRepo(s.api, store);
      final repo = SyncedRecordsRepo(s.api, store, profiles: profiles);
      final p = await profiles.add('서아', 0); // 'local-' id
      final r = await repo.add(shakeReport('q-1', 4, profileId: p.id));
      expect(r.anyNewBest, isTrue); // 기기 판정
      await repo.add(shakeReport('q-2', 6, profileId: p.id));
      expect((await repo.queue()).map((q) => q['id']), ['q-1', 'q-2']);
      final offline = await repo.summary();
      expect(offline.sessionsToday, 2); // 기기 기록
      s.online = true;
      expect(await repo.flush(), 2);
      expect(await repo.queue(), isEmpty);
      expect(s.sessions.keys, ['q-1', 'q-2']);
      // 오프라인 닉네임은 서버 id로 바뀌어서 감
      final sentPlayer = (s.sessions['q-1']!['body']['players'] as List).single;
      expect(sentPlayer['profile_id'], 'srv1');
      // 다시 보내도 중복 없음
      expect(await repo.flush(), 0);
    });

    test('서버가 400으로 거절한 판은 버리고 다음 판은 보냄', () async {
      final s = FakeV1();
      final store = MemoryStore();
      final repo = SyncedRecordsRepo(s.api, store);
      await store.set('session_queue_v1', jsonEncode([
        {'id': 'bad', 'game_type': 'SHAKE_COUNT', 'players': []},
        shakeReport('ok-1', 2).toJson(),
      ]));
      expect(await repo.flush(), 2);
      expect(s.sessions.keys, ['ok-1']);
      expect(await repo.queue(), isEmpty);
    });
  });

  test('/v1/records 응답 → 화면 모양', () {
    final now = DateTime.now();
    final s = recordsFromServer({
      'today': {'games': 3, 'new_bests': 2, 'sessions': [
        {'game_type': 'BOMB_PASS'}, {'game_type': 'BOMB_PASS'}, {'game_type': 'TARGET_ROLL'},
      ]},
      'bests': [
        {'game_type': 'TARGET_ROLL', 'metric_key': 'score', 'value': 70, 'unit': '점',
         'higher_is_better': true, 'nickname': '하늘', 'at': now.toUtc().toIso8601String()},
        {'game_type': 'CURLING', 'metric_key': 'closest_mm', 'value': 86, 'unit': 'mm',
         'higher_is_better': false, 'nickname': '도윤', 'at': '2020-01-01T00:00:00Z'},
      ],
      'recent': [
        {'game_ref': 'mine:abc', 'title': '공룡 알 폭탄', 'game_type': 'BOMB_PASS',
         'players': [{}, {}, {}], 'played_at': now.toIso8601String()},
      ],
    }, now: now);
    expect(s.sessionsToday, 3);
    expect(s.gameTypesToday, 2);
    expect(s.newBestsToday, 2);
    expect(s.bests.first.metric.label, '70점');
    expect(s.bests.first.newToday, isTrue);
    expect(s.bests.last.metric.higherIsBetter, isFalse);
    expect(s.bests.last.newToday, isFalse);
    expect(s.recent.single.players, 3);
  });

  test('색 이름 ↔ 번호', () {
    expect(colorToServer(5), 'pink');
    expect(colorFromServer('green'), 2);
    expect(colorFromServer('3'), 3);
    expect(colorFromServer(null), 0);
  });
}
