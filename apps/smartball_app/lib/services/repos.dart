// 내 게임 · 기록 저장소.
//
// 백엔드(계정·가족·아이 프로필)가 다시 설계되는 중이라, 화면은 이 인터페이스만 본다.
// 지금은 기기 안(shared_preferences, JSON)에 저장하는 구현을 쓴다.

import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:shared_preferences/shared_preferences.dart';

import '../game/rule.dart';
import '../game/session_report.dart';

/// 문자열 키-값 저장. 앱은 shared_preferences, 테스트는 메모리.
abstract class KeyValueStore {
  Future<String?> get(String key);
  Future<void> set(String key, String value);
}

class PrefsStore implements KeyValueStore {
  @override
  Future<String?> get(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);
  @override
  Future<void> set(String key, String value) async =>
      (await SharedPreferences.getInstance()).setString(key, value);
}

class MemoryStore implements KeyValueStore {
  final data = <String, String>{};
  @override
  Future<String?> get(String key) async => data[key];
  @override
  Future<void> set(String key, String value) async => data[key] = value;
}

// ---------------- 게임 ----------------

class MyGame {
  const MyGame(
      {required this.id,
      required this.rule,
      this.request,
      required this.source,
      required this.createdAt,
      this.played = 0});
  final String id;
  final Rule rule;
  final String? request;
  final String source; // ai | edit
  final DateTime createdAt;
  final int played;

  Map<String, dynamic> toJson() => {
        'id': id,
        'rule': rule.json,
        'request': request,
        'source': source,
        'created_at': createdAt.toIso8601String(),
        'played': played,
      };

  static MyGame? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return MyGame(
        id: '${j['id']}',
        rule: Rule.fromJson(Map<String, dynamic>.from(j['rule'] as Map)),
        request: j['request'] as String?,
        source: '${j['source'] ?? 'ai'}',
        createdAt: DateTime.parse('${j['created_at']}'),
        played: (j['played'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  MyGame copyWith({int? played}) => MyGame(
      id: id,
      rule: rule,
      request: request,
      source: source,
      createdAt: createdAt,
      played: played ?? this.played);
}

abstract class GamesRepo {
  /// 내가 만든 게임 (최근 것 먼저).
  Future<List<MyGame>> mine();

  /// 저장하고 id를 돌려준다. 같은 규칙(정규화한 JSON이 같음)이면 있던 id.
  Future<String> save(Rule rule, {String? request, String source = 'ai'});

  Future<void> delete(String id);

  Future<void> markPlayed(String id);
}

/// 키 순서와 상관없는 JSON 문자열 (같은 규칙인지 비교용). id는 빼고 비교한다.
String canonicalRule(Map<String, dynamic> json) {
  Object? norm(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => '$k').toList()..sort();
      return {for (final k in keys) k: norm(v[k])};
    }
    if (v is List) return [for (final e in v) norm(e)];
    return v;
  }

  final copy = Map<String, dynamic>.from(json)..remove('id');
  return jsonEncode(norm(copy));
}

class LocalGamesRepo implements GamesRepo {
  LocalGamesRepo(this.store, {Random? random}) : _random = random ?? Random();
  final KeyValueStore store;
  final Random _random;
  static const _key = 'my_games_v1';

  Future<List<MyGame>> _load() async {
    final s = await store.get(_key);
    if (s == null) return [];
    try {
      return [
        for (final j in jsonDecode(s) as List)
          if (MyGame.fromJson(j) case final g?) g
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(List<MyGame> games) =>
      store.set(_key, jsonEncode([for (final g in games) g.toJson()]));

  @override
  Future<List<MyGame>> mine() async =>
      (await _load())..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<String> save(Rule rule,
      {String? request, String source = 'ai'}) async {
    final games = await _load();
    final key = canonicalRule(rule.json);
    for (final g in games) {
      if (canonicalRule(g.rule.json) == key) return g.id;
    }
    const abc = 'abcdefghijkmnpqrstuvwxyz23456789';
    final id = List.generate(8, (_) => abc[_random.nextInt(abc.length)]).join();
    games.add(MyGame(
        id: id,
        rule: rule,
        request: request,
        source: source,
        createdAt: DateTime.now()));
    await _write(games);
    return id;
  }

  @override
  Future<void> delete(String id) async =>
      _write((await _load()).where((g) => g.id != id).toList());

  @override
  Future<void> markPlayed(String id) async {
    final games = await _load();
    await _write([
      for (final g in games) g.id == id ? g.copyWith(played: g.played + 1) : g
    ]);
  }
}

// ---------------- 닉네임 ----------------

class Profile {
  const Profile(this.id, this.nickname, this.color);
  final String id;
  final String nickname;

  /// 색 번호 (0~[profileColors] 길이-1).
  final int color;

  Map<String, dynamic> toJson() =>
      {'id': id, 'nickname': nickname, 'color': color};
  static Profile? fromJson(Object? j) => j is Map && j['id'] != null
      ? Profile(
          '${j['id']}', '${j['nickname']}', (j['color'] as num?)?.toInt() ?? 0)
      : null;
}

class ProfileError implements Exception {
  ProfileError(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class ProfilesRepo {
  static const maxProfiles = 6;
  static const maxLength = 10;
  Future<List<Profile>> list();
  Future<Profile> add(String nickname, int color);
  Future<Profile> update(String id, {String? nickname, int? color});
  Future<void> delete(String id);
}

/// 닉네임 검사. 틀리면 아이에게 보일 말.
String? checkNickname(String name, List<Profile> others, {String? exceptId}) {
  final n = name.trim();
  if (n.isEmpty) return '이름을 써 줘';
  if (n.characters.length > ProfilesRepo.maxLength) {
    return '${ProfilesRepo.maxLength}글자까지 돼요';
  }
  if (others.any((p) => p.id != exceptId && p.nickname == n)) {
    return '이미 있는 이름이에요';
  }
  return null;
}

class LocalProfilesRepo implements ProfilesRepo {
  LocalProfilesRepo(this.store, {this.idPrefix = ''});
  final KeyValueStore store;
  static const _key = 'profiles_v1';

  /// 새 id 앞에 붙일 글자 (서버에 아직 없는 이름은 'local-').
  final String idPrefix;

  /// 서버 목록으로 통째로 바꾼다 (캐시).
  Future<void> replaceAll(List<Profile> ps) => _write(ps);

  @override
  Future<List<Profile>> list() async {
    final s = await store.get(_key);
    if (s == null) return [];
    try {
      return [
        for (final j in jsonDecode(s) as List)
          if (Profile.fromJson(j) case final p?) p
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(List<Profile> ps) =>
      store.set(_key, jsonEncode([for (final p in ps) p.toJson()]));

  @override
  Future<Profile> add(String nickname, int color) async {
    final ps = await list();
    if (ps.length >= ProfilesRepo.maxProfiles) {
      throw ProfileError('이름은 ${ProfilesRepo.maxProfiles}개까지 만들 수 있어요');
    }
    final why = checkNickname(nickname, ps);
    if (why != null) throw ProfileError(why);
    final p = Profile('$idPrefix${newUuid()}', nickname.trim(), color);
    await _write([...ps, p]);
    return p;
  }

  @override
  Future<Profile> update(String id, {String? nickname, int? color}) async {
    final ps = await list();
    final i = ps.indexWhere((p) => p.id == id);
    if (i < 0) throw ProfileError('없는 이름이에요');
    if (nickname != null) {
      final why = checkNickname(nickname, ps, exceptId: id);
      if (why != null) throw ProfileError(why);
    }
    final p =
        Profile(id, nickname?.trim() ?? ps[i].nickname, color ?? ps[i].color);
    ps[i] = p;
    await _write(ps);
    return p;
  }

  @override
  Future<void> delete(String id) async =>
      _write((await list()).where((p) => p.id != id).toList());
}

// ---------------- 기록 ----------------

class SaveResult {
  const SaveResult(this.newBest, this.previousBest);
  final bool newBest;
  final num? previousBest;
}

class SessionSaved {
  const SessionSaved(this.bySlot);

  /// 사람 자리(1부터) → 새 기록인지.
  final Map<int, SaveResult> bySlot;
  bool get anyNewBest => bySlot.values.any((r) => r.newBest);
}

class BestRecord {
  const BestRecord(
      this.gameType, this.title, this.metric, this.at, this.newToday, this.who);
  final GameType gameType;
  final String title;
  final Metric metric;
  final DateTime at;
  final bool newToday;

  /// 기록한 사람 이름.
  final String who;
}

class RecentGame {
  const RecentGame(this.gameRef, this.title, this.gameType, this.players,
      this.at, this.rule);
  final String gameRef;
  final String title;
  final GameType gameType;
  final int players;
  final DateTime at;

  /// 다시 하기용 (저장돼 있으면).
  final Rule? rule;
}

class RecordsSummary {
  const RecordsSummary(
      {required this.sessionsToday,
      required this.gameTypesToday,
      required this.newBestsToday,
      required this.bests,
      required this.recent});
  final int sessionsToday, gameTypesToday, newBestsToday;
  final List<BestRecord> bests;
  final List<RecentGame> recent;
  bool get isEmpty => bests.isEmpty && recent.isEmpty && sessionsToday == 0;
}

abstract class RecordsRepo {
  Future<SessionSaved> add(SessionReport report, {Rule? rule});

  /// [profileId]가 있으면 그 닉네임 것만.
  Future<RecordsSummary> summary({String? profileId, DateTime? now});
}

class LocalRecordsRepo implements RecordsRepo {
  LocalRecordsRepo(this.store);
  final KeyValueStore store;
  static const _key = 'sessions_v2';
  static const keep = 500;

  Future<List<Map<String, dynamic>>> _load() async {
    final s = await store.get(_key);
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

  static String _who(PlayerResult p) => p.profileId ?? 'name:${p.name}';

  static List<PlayerResult> _players(Map<String, dynamic> s) => [
        for (final p in (s['players'] as List? ?? const []))
          if (p is Map) PlayerResult.fromJson(p)
      ];

  @override
  Future<SessionSaved> add(SessionReport report, {Rule? rule}) async {
    final all = await _load();
    if (all.any((s) => s['id'] == report.id)) {
      return SessionSaved(Map<int, SaveResult>.from({}));
    }
    final bySlot = <int, SaveResult>{};
    final newBestSlots = <int>[];
    for (final p in report.players) {
      final m = p.metric;
      if (m == null) continue;
      num? prev;
      for (final s in all) {
        if (s['game_type'] != report.gameType.code) continue;
        for (final q in _players(s)) {
          final qm = q.metric;
          if (qm == null || qm.key != m.key || _who(q) != _who(p)) continue;
          if (prev == null ||
              (m.higherIsBetter ? qm.value > prev : qm.value < prev)) {
            prev = qm.value;
          }
        }
      }
      final best =
          prev == null ? (m.value > 0 || !m.higherIsBetter) : m.beats(prev);
      bySlot[p.slot] = SaveResult(best, prev);
      if (best) newBestSlots.add(p.slot);
    }
    all.add({
      ...report.toJson(),
      'new_best_slots': newBestSlots,
      if (rule != null) 'rule': rule.json,
    });
    if (all.length > keep) all.removeRange(0, all.length - keep);
    await store.set(_key, jsonEncode(all));
    return SessionSaved(bySlot);
  }

  @override
  Future<RecordsSummary> summary({String? profileId, DateTime? now}) async {
    var all = await _load();
    if (profileId != null) {
      all = [
        for (final s in all)
          if (_players(s).any((p) => p.profileId == profileId)) s
      ];
    }
    final n = now ?? DateTime.now();
    final midnight = DateTime(n.year, n.month, n.day);
    DateTime at(Map<String, dynamic> s) =>
        DateTime.tryParse('${s['ended_at']}')?.toLocal() ?? DateTime(2000);
    final today = [
      for (final s in all)
        if (!at(s).isBefore(midnight)) s
    ];

    // (game_type, key)마다 가장 좋은 기록
    final bests = <String, (Map<String, dynamic>, PlayerResult, Metric)>{};
    for (final s in all) {
      for (final p in _players(s)) {
        if (profileId != null && p.profileId != profileId) continue;
        final m = p.metric;
        if (m == null) continue;
        final k = '${s['game_type']}|${m.key}';
        final cur = bests[k];
        if (cur == null || m.beats(cur.$3.value)) bests[k] = (s, p, m);
      }
    }
    bool newBestSlot(Map<String, dynamic> s, int slot) =>
        (s['new_best_slots'] as List? ?? const []).contains(slot);
    final bestList = [
      for (final (s, p, m) in bests.values)
        if (GameType.fromCode(s['game_type']) case final t?)
          BestRecord(t, t.label, m, at(s),
              !at(s).isBefore(midnight) && newBestSlot(s, p.slot), p.name),
    ]..sort((a, b) => b.at.compareTo(a.at));

    final recent = <RecentGame>[];
    for (final s in all.reversed) {
      final t = GameType.fromCode(s['game_type']);
      if (t == null) continue;
      Rule? rule;
      if (s['rule'] is Map) {
        try {
          rule = Rule.fromJson(Map<String, dynamic>.from(s['rule'] as Map));
        } catch (_) {}
      }
      recent.add(RecentGame('${s['game_ref']}', '${s['title']}', t,
          _players(s).length, at(s), rule));
      if (recent.length >= 10) break;
    }

    var newBests = 0;
    for (final s in today) {
      final slots = (s['new_best_slots'] as List? ?? const []);
      if (profileId == null) {
        newBests += slots.length;
      } else {
        newBests += _players(s)
            .where((p) => p.profileId == profileId && slots.contains(p.slot))
            .length;
      }
    }

    return RecordsSummary(
      sessionsToday: today.length,
      gameTypesToday: today.map((s) => s['game_type']).toSet().length,
      newBestsToday: newBests,
      bests: bestList,
      recent: recent,
    );
  }
}
