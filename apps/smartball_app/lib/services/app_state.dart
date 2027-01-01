import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ball/ball_link.dart';
import '../ball/ball_manager.dart';
import '../game/rule.dart';
import '../protocol/messages.dart';
import 'api_client.dart';
import 'app_services.dart';
import 'remote_repos.dart';
import 'repos.dart';

/// 앱 전체에서 하나씩 쓰는 것들.
class AppServices {
  AppServices() {
    speech.enabled = () => settings.sound;
    speech.ball = () => settings.ballVoice ? talkingBall : null;
  }

  final balls = BallManager();
  final settings = Settings();
  final speech = Speech();
  final store = PrefsStore();

  late final SyncedProfilesRepo _profiles =
      SyncedProfilesRepo(() => api, store);
  late ProfilesRepo profiles = _profiles;
  late GamesRepo games = SyncedGamesRepo(() => api, store);
  late RecordsRepo records =
      SyncedRecordsRepo(() => api, store, profiles: _profiles);

  /// 오늘 남은 AI 횟수 (`/v1/me`, 만들기·고치기 응답). 모르면 null.
  final quotaLeft = ValueNotifier<int?>(null);

  /// 시뮬레이터 화면 확인용 (서버·공·마이크 없이).
  bool demo = false;

  static const appVersion = '1.0.0';

  ApiClient get api => ApiClient(settings.serverUrl,
      deviceId: settings.deviceId, appVersion: appVersion);

  /// 앱 시작: `/v1/me` (닉네임·공·AI 횟수), 못 보낸 기록 보내기, 공 등록 감시.
  Future<void> start() async {
    if (demo) return;
    balls.addListener(_onBalls);
    balls.onNote = (n) => unawaited(_noteBall(n));
    // 지난번에 쓰던 공을 저절로 잇는다 (그 자리에 가상 공이 있으면 바꾼다)
    for (final e in {...settings.lastBalls}.entries) {
      await balls.restore(e.key, id: e.value.$1, name: e.value.$2);
    }
    unawaited(refreshMe());
  }

  /// 사람이 직접 끊음: 다음에 켤 때도 저절로 잇지 않는다.
  Future<void> disconnectBall(String slot) async {
    await balls.remove(slot);
    await settings.forgetBall(slot);
  }

  /// 공 연결 기록: 이 폰에만 최근 [_maxNotes]줄 남긴다 (자꾸 끊길 때 이유 찾기용).
  static const _notesKey = 'ball_notes_v1', _maxNotes = 80;

  Future<void> _noteBall(String note) async {
    final p = await SharedPreferences.getInstance();
    final at = DateTime.now().toIso8601String().substring(5, 19);
    final all = [...?p.getStringList(_notesKey), '$at $note'];
    await p.setStringList(
        _notesKey, all.sublist(max(0, all.length - _maxNotes)));
  }

  Future<MeInfo?> refreshMe() async {
    try {
      final me = await api.me();
      quotaLeft.value = me.quotaLeft;
      // 닉네임 캐시도 서버 것으로 (오프라인 때 만든 이름은 여기서 올라간다)
      await _profiles.sync();
      if (records is SyncedRecordsRepo) {
        await (records as SyncedRecordsRepo).flush();
      }
      return me;
    } catch (_) {
      return null;
    }
  }

  // ---- 공 등록 (연결될 때마다 PUT /v1/balls/<chip_id>) ----

  final _registered = <String, String>{}; // chipId → 마지막으로 보낸 상태

  void _onBalls() {
    for (final l in balls.connected) {
      if (l.chipId case final id? when !l.isVirtual) {
        unawaited(settings.rememberBall(l.slot, id, l.name));
      }
      unawaited(registerBall(l));
    }
  }

  Future<void> registerBall(BallLink l) async {
    final chip = l.chipId;
    if (chip == null || demo) return;
    final st = l.status;
    final nick = settings.ballNameOf(chipId: chip, slot: l.slot);
    final sig = '${l.name}|$nick|${st?.firmware}|${st?.battery}';
    if (_registered[chip] == sig) return;
    _registered[chip] = sig;
    try {
      await api.putBall(chip,
          bleName: l.name,
          nickname: nick,
          fwVersion: st?.firmware,
          battery: st?.battery);
    } catch (_) {
      _registered.remove(chip); // 다음 변화 때 다시
    }
  }

  // ---- 기본 게임 (GET /v1/catalog, ETag 캐시, 없으면 앱 자산) ----

  static const _catKey = 'catalog_raw_v1', _etagKey = 'catalog_etag_v1';
  List<Rule>? _catalog;

  Future<List<Rule>> catalog() async {
    if (demo) return loadBuiltInGames();
    try {
      final etag = await store.get(_etagKey);
      final cached = await store.get(_catKey);
      final r = await api.catalog(etag: cached == null ? null : etag);
      if (r.notModified && cached != null) {
        return _catalog ??= ApiClient.parseCatalog(cached);
      }
      if (r.raw != null && r.rules.isNotEmpty) {
        await store.set(_catKey, r.raw!);
        if (r.etag != null) await store.set(_etagKey, r.etag!);
        return _catalog = r.rules;
      }
    } catch (_) {}
    if (_catalog != null) return _catalog!;
    final cached = await store.get(_catKey);
    if (cached != null) {
      try {
        final rules = ApiClient.parseCatalog(cached);
        if (rules.isNotEmpty) return _catalog = rules;
      } catch (_) {}
    }
    return loadBuiltInGames();
  }

  /// 화면에 보일 공 이름: 별명이 있으면 별명, 없으면 "공 A".
  String ballLabel(BallLink l) =>
      settings.ballNameOf(chipId: l.chipId, slot: l.slot) ?? '공 ${l.slot}';

  /// 별명 바꾸기 (서버에도 바로 보낸다).
  Future<void> renameBall(BallLink l, String name) async {
    await settings.setBallName(chipId: l.chipId, slot: l.slot, name: name);
    unawaited(registerBall(l));
  }

  /// 처음부터 다시 하기 ("로그아웃"): 공 연결을 끊고 이 폰의 닉네임·내 게임·기록·설정을
  /// 모두 지운다. 새 기기 ID가 생기므로 서버의 예전 기록과도 이어지지 않는다.
  Future<void> resetAll() async {
    for (final s in BallManager.slots) {
      await balls.remove(s); // 다시 잇는 중인 공도
    }
    _registered.clear();
    _catalog = null;
    quotaLeft.value = null;
    await settings.clearAll();
  }

  /// 스피커로 말할 수 있는 첫 번째 공.
  BallLink? get talkingBall =>
      balls.connected
      .where((l) => l.canSpeak && l.status?.saving != true)
      .firstOrNull;

  /// 연결된 모든 공에 명령 (화면 상태와 같은 빛). 응답은 기다리지 않는다.
  void ballAll(BallCommand cmd) {
    if (demo) return;
    for (final l in balls.connected) {
      l.send(cmd);
    }
  }

  /// 공이 하나도 없으면 설정에 따라 가상 공 A를 넣는다. 공이 있으면 true.
  Future<bool> ensureBall() async {
    if (balls.connected.isNotEmpty) return true;
    if (settings.virtualBall) {
      await balls.addVirtual('A');
      return true;
    }
    return false;
  }
}

final app = AppServices();

/// 화면 상태별 공 빛 (디자인 v2).
class BallLight {
  static const listening = LedCommand(0, 90, 255);
  static const thinking = LedCommand(140, 60, 255);
  static const off = LedCommand.off();
  static const intro = PatCommand(BallPattern.go);
  static const win = PatCommand(BallPattern.ok);
  static const lose = PatCommand(BallPattern.fail);
}
