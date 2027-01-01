// 서버(/v1) 저장소 + 기기 저장소 대체 (백엔드 설계 v3 §5-2, §5-4, §5-7, §6-4).
//
// 서버에 닿으면 서버가 정본이다. 닿지 않으면 기기 안에 저장하고, 다시 닿으면 보낸다.
// 기록(한 판)은 앱이 만든 UUID로 보내므로 같은 판을 여러 번 보내도 한 번만 저장된다.

import 'dart:convert';

import '../game/rule.dart';
import '../game/session_report.dart';
import 'api_client.dart';
import 'repos.dart';

typedef ApiFactory = ApiClient Function();

/// 닉네임 색 번호 ↔ 서버 문자열 (서버는 색을 글자로 저장).
const profileColorNames = [
  'blue',
  'orange',
  'green',
  'violet',
  'yellow',
  'pink'
];

String colorToServer(int i) => profileColorNames[i % profileColorNames.length];

int colorFromServer(Object? v) {
  if (v is int) return v;
  final s = '${v ?? ''}'.trim().toLowerCase();
  final i = profileColorNames.indexOf(s);
  if (i >= 0) return i;
  return int.tryParse(s) ?? 0;
}

Profile profileFromServer(Map j) =>
    Profile('${j['id']}', '${j['nickname']}', colorFromServer(j['color']));

bool isLocalId(String id) => id.startsWith('local-');

// ---------------------------------------------------------------- 닉네임

class SyncedProfilesRepo implements ProfilesRepo {
  SyncedProfilesRepo(this.api, this.store)
      : cache = LocalProfilesRepo(store, idPrefix: 'local-');

  final ApiFactory api;
  final KeyValueStore store;

  /// 서버 목록 캐시 + 서버에 아직 못 보낸 이름('local-' id).
  final LocalProfilesRepo cache;
  static const _mapKey = 'profile_id_map_v1';

  /// 오프라인 때 만든 id → 서버 id.
  Future<Map<String, String>> idMap() async {
    final s = await store.get(_mapKey);
    if (s == null) return {};
    try {
      return Map<String, String>.from(jsonDecode(s) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<String?> resolve(String? id) async {
    if (id == null || !isLocalId(id)) return id;
    return (await idMap())[id];
  }

  /// 서버에 못 보낸 이름을 보내고 서버 목록으로 캐시를 바꾼다. 오프라인이면 예외.
  Future<List<Profile>> sync() async {
    final a = api();
    final cached = await cache.list();
    final map = await idMap();
    for (final p in cached.where((p) => isLocalId(p.id))) {
      try {
        final j = await a.postJson('/profiles',
            {'nickname': p.nickname, 'color': colorToServer(p.color)});
        map[p.id] = '${(j['profile'] as Map)['id']}';
      } on ServerException catch (e) {
        if (e.code == 'NICKNAME_TAKEN') {
          // 다른 곳에서 같은 이름을 이미 만들었으면 그 이름에 잇는다
          final list = await a.getJson('/profiles');
          for (final r in (list['profiles'] as List)) {
            if (r is Map && r['nickname'] == p.nickname) {
              map[p.id] = '${r['id']}';
            }
          }
        }
      }
    }
    await store.set(_mapKey, jsonEncode(map));
    final j = await a.getJson('/profiles');
    final ps = [
      for (final r in (j['profiles'] as List? ?? const []))
        if (r is Map) profileFromServer(r)
    ];
    await cache.replaceAll(ps);
    return ps;
  }

  @override
  Future<List<Profile>> list() async {
    try {
      return await sync();
    } on OfflineException {
      return cache.list();
    } on ServerException {
      return cache.list();
    }
  }

  ProfileError _err(ServerException e) => ProfileError(e.hint ?? '저장하지 못했어요');

  @override
  Future<Profile> add(String nickname, int color) async {
    final why = checkNickname(nickname, await cache.list());
    if (why != null) throw ProfileError(why);
    try {
      final j = await api().postJson('/profiles',
          {'nickname': nickname.trim(), 'color': colorToServer(color)});
      final p = profileFromServer(j['profile'] as Map);
      await cache.replaceAll([...await cache.list(), p]);
      return p;
    } on ServerException catch (e) {
      throw _err(e);
    } on OfflineException {
      return cache.add(nickname, color); // 'local-' id, 다음에 서버에 닿으면 보냄
    }
  }

  @override
  Future<Profile> update(String id, {String? nickname, int? color}) async {
    if (isLocalId(id)) {
      return cache.update(id, nickname: nickname, color: color);
    }
    try {
      final j = await api().patchJson('/profiles/$id', {
        if (nickname != null) 'nickname': nickname.trim(),
        if (color != null) 'color': colorToServer(color),
      });
      final p = profileFromServer(j['profile'] as Map);
      final ps = await cache.list();
      await cache.replaceAll([for (final q in ps) q.id == id ? p : q]);
      return p;
    } on ServerException catch (e) {
      throw _err(e);
    } on OfflineException {
      throw ProfileError('게임 서버에 연결되면 바꿀 수 있어요');
    }
  }

  @override
  Future<void> delete(String id) async {
    if (!isLocalId(id)) {
      try {
        await api().deleteJson('/profiles/$id');
      } on ServerException catch (e) {
        if (e.status != 404) throw _err(e);
      } on OfflineException {
        throw ProfileError('게임 서버에 연결되면 지울 수 있어요');
      }
    }
    await cache.delete(id);
  }
}

// ---------------------------------------------------------------- 내 게임

MyGame? gameFromServer(Map j) {
  try {
    return MyGame(
      id: '${j['id']}',
      rule: Rule.fromJson(Map<String, dynamic>.from(j['rule'] as Map)),
      request: j['request_text'] as String?,
      source: '${j['source'] ?? 'ai'}',
      createdAt: DateTime.tryParse('${j['created_at']}') ?? DateTime.now(),
    );
  } catch (_) {
    return null;
  }
}

class SyncedGamesRepo implements GamesRepo {
  SyncedGamesRepo(this.api, this.store) : pending = LocalGamesRepo(store);

  final ApiFactory api;
  final KeyValueStore store;

  /// 서버에 아직 못 보낸 게임.
  final LocalGamesRepo pending;
  static const _cacheKey = 'my_games_server_cache_v1';

  Future<List<MyGame>> _cached() async {
    final s = await store.get(_cacheKey);
    if (s == null) return [];
    try {
      return [
        for (final j in jsonDecode(s) as List)
          if (j is Map)
            if (gameFromServer(j) case final g?) g
      ];
    } catch (_) {
      return [];
    }
  }

  Future<String> _post(ApiClient a, MyGame g) async {
    final j = await a.postJson('/games', {
      'rule': g.rule.json,
      if (g.request != null) 'request_text': g.request,
      'source': g.source,
    });
    return '${(j['game'] as Map)['id']}';
  }

  @override
  Future<List<MyGame>> mine() async {
    final a = api();
    try {
      for (final g in await pending.mine()) {
        try {
          await _post(a, g);
          await pending.delete(g.id);
        } on ServerException {
          await pending.delete(g.id); // 서버가 받지 않는 규칙은 버린다
        }
      }
      final j = await a.getJson('/games');
      final raw = [
        for (final r in (j['games'] as List? ?? const []))
          if (r is Map) r
      ];
      await store.set(_cacheKey, jsonEncode(raw));
      return [
        for (final r in raw)
          if (gameFromServer(r) case final g?) g
      ];
    } on OfflineException {
      return [...await pending.mine(), ...await _cached()];
    }
  }

  @override
  Future<String> save(Rule rule,
      {String? request, String source = 'ai'}) async {
    try {
      final j = await api().postJson('/games', {
        'rule': rule.json,
        if (request != null && request.isNotEmpty) 'request_text': request,
        'source': source,
      });
      return '${(j['game'] as Map)['id']}';
    } on OfflineException {
      return pending.save(rule, request: request, source: source);
    }
  }

  @override
  Future<void> delete(String id) async {
    final local = await pending.mine();
    if (local.any((g) => g.id == id)) {
      await pending.delete(id);
      return;
    }
    try {
      await api().deleteJson('/games/$id');
    } on ServerException catch (e) {
      if (e.status != 404) rethrow;
    }
  }

  /// 서버에는 "한 횟수"가 없다 (기록에서 센다). 기기 게임만 센다.
  @override
  Future<void> markPlayed(String id) => pending.markPlayed(id);
}

// ---------------------------------------------------------------- 기록

class SyncedRecordsRepo implements RecordsRepo {
  SyncedRecordsRepo(this.api, this.store, {this.profiles})
      : local = LocalRecordsRepo(store);

  final ApiFactory api;
  final KeyValueStore store;
  final SyncedProfilesRepo? profiles;

  /// 오프라인 때 보여 줄 기기 안 기록 (서버에 보낸 판도 같이 남긴다).
  final LocalRecordsRepo local;
  static const _queueKey = 'session_queue_v1';

  Future<List<Map<String, dynamic>>> queue() async {
    final s = await store.get(_queueKey);
    if (s == null) return [];
    try {
      return [
        for (final j in jsonDecode(s) as List)
          Map<String, dynamic>.from(j as Map)
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _setQueue(List<Map<String, dynamic>> q) =>
      store.set(_queueKey, jsonEncode(q));

  /// 'local-' 닉네임 id를 서버 id로 바꾼다. 아직 모르면 이름만 보낸다.
  Future<Map<String, dynamic>> _wire(Map<String, dynamic> session) async {
    final out = Map<String, dynamic>.from(session)
      ..['app_version'] = api().appVersion;
    final players = <Map<String, dynamic>>[];
    for (final p in (session['players'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(p as Map);
      final id = m['profile_id'] as String?;
      if (id != null && isLocalId(id)) {
        m['profile_id'] = await profiles?.resolve(id);
      }
      final metric = m['metric'];
      if (metric == null) m.remove('metric');
      players.add(m);
    }
    out['players'] = players;
    return out;
  }

  static SessionSaved _saved(Map<String, dynamic> j) => SessionSaved({
        for (final p in (j['players'] as List? ?? const []))
          if (p is Map)
            (p['slot'] as num).toInt():
                SaveResult(p['new_best'] == true, p['previous_best'] as num?),
      });

  /// 대기열을 순서대로 보낸다. 보낸 수를 돌려준다. 서버에 못 닿으면 거기서 멈춤.
  Future<int> flush() async {
    var q = await queue();
    if (q.isEmpty) return 0;
    if (profiles != null &&
        q.any((s) => '${s['players']}'.contains('local-'))) {
      try {
        await profiles!.sync();
      } catch (_) {}
    }
    final a = api();
    var sent = 0;
    while (q.isNotEmpty) {
      try {
        await a.postJson('/sessions', await _wire(q.first));
      } on OfflineException {
        break;
      } on ServerException catch (e) {
        if (e.status >= 500) break; // 서버 문제: 다음에 다시
        // 400대: 이 판은 서버가 받지 않음 → 버린다 (기기 기록에는 남아 있음)
      }
      q = q.sublist(1);
      sent++;
      await _setQueue(q);
    }
    return sent;
  }

  @override
  Future<SessionSaved> add(SessionReport report, {Rule? rule}) async {
    final localResult = await local.add(report, rule: rule);
    await flush();
    if ((await queue()).isNotEmpty) {
      await _setQueue([...await queue(), report.toJson()]);
      return localResult;
    }
    try {
      return _saved(
          await api().postJson('/sessions', await _wire(report.toJson())));
    } on OfflineException {
      await _setQueue([...await queue(), report.toJson()]);
      return localResult;
    } on ServerException catch (e) {
      if (e.status >= 500) await _setQueue([...await queue(), report.toJson()]);
      return localResult;
    }
  }

  @override
  Future<RecordsSummary> summary({String? profileId, DateTime? now}) async {
    if (profileId != null && isLocalId(profileId)) {
      final real = await profiles?.resolve(profileId);
      if (real == null) return local.summary(profileId: profileId, now: now);
      profileId = real;
    }
    try {
      await flush();
      final j = await api().getJson(
          '/records', {if (profileId != null) 'profile_id': profileId});
      return recordsFromServer(j, now: now);
    } on OfflineException {
      return local.summary(profileId: profileId, now: now);
    } on ServerException {
      return local.summary(profileId: profileId, now: now);
    }
  }
}

/// `GET /v1/records` → 화면 모양.
RecordsSummary recordsFromServer(Map<String, dynamic> j, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final midnight = DateTime(n.year, n.month, n.day);
  DateTime at(Object? s) =>
      DateTime.tryParse('${s ?? ''}')?.toLocal() ?? DateTime(2000);
  final today = (j['today'] as Map?) ?? const {};
  final todaySessions = [
    for (final s in (today['sessions'] as List? ?? const []))
      if (s is Map) s
  ];
  final bests = <BestRecord>[];
  for (final b in (j['bests'] as List? ?? const [])) {
    if (b is! Map) continue;
    final t = GameType.fromCode(b['game_type']);
    if (t == null || b['value'] is! num) continue;
    final when = at(b['at']);
    bests.add(BestRecord(
      t,
      t.label,
      Metric('${b['metric_key']}', b['value'] as num, '${b['unit'] ?? ''}',
          b['higher_is_better'] != false),
      when,
      !when.isBefore(midnight),
      '${b['nickname'] ?? ''}',
    ));
  }
  bests.sort((a, b) => b.at.compareTo(a.at));
  final recent = <RecentGame>[];
  for (final s in (j['recent'] as List? ?? const [])) {
    if (s is! Map) continue;
    final t = GameType.fromCode(s['game_type']);
    if (t == null) continue;
    recent.add(RecentGame(
        '${s['game_ref'] ?? ''}',
        '${s['title'] ?? t.label}',
        t,
        (s['players'] as List?)?.length ?? 1,
        at(s['played_at'] ?? s['ended_at']),
        null));
  }
  return RecordsSummary(
    sessionsToday: (today['games'] as num?)?.toInt() ?? todaySessions.length,
    gameTypesToday: todaySessions.map((s) => s['game_type']).toSet().length,
    newBestsToday: (today['new_bests'] as num?)?.toInt() ?? 0,
    bests: bests,
    recent: recent,
  );
}
