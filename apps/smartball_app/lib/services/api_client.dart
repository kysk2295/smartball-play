import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../game/mat.dart';
import '../game/rule.dart';
import '../game/rule_changes.dart';
import '../game/vision_game.dart';
import '../game/vision_scoring.dart';

class GeneratedRule {
  GeneratedRule(this.rule, this.explain,
      {this.changes = const [], this.source, this.quotaLeft});
  final Rule rule;
  final String explain;

  /// `/rules/edit`가 돌려준 바뀐 항목.
  final List<RuleChange> changes;
  final String? source;

  /// 오늘 남은 AI 횟수 (서버가 알려 주면).
  final int? quotaLeft;
}

/// 공과 주고받은 말 한 줄.
class TalkLine {
  const TalkLine(this.child, this.text);

  /// 아이가 한 말이면 true, 공이 한 말이면 false.
  final bool child;
  final String text;
}

/// `/chat`: 공이 할 말과 할 일.
class TalkAnswer {
  const TalkAnswer(
      {required this.reply,
      this.light = 'yellow',
      this.keepLight = false,
      this.buzz = false,
      this.end = false,
      this.gameRequest});
  final String reply;

  /// red · orange · yellow · green · blue · purple · pink · white · rainbow · off
  final String light;

  /// 아이가 부탁한 빛: 말이 끝나도 그대로 둔다.
  final bool keepLight;
  final bool buzz;

  /// 이야기를 마친다.
  final bool end;

  /// 이 말로 게임을 만든다.
  final String? gameRequest;

  factory TalkAnswer.fromJson(Map<String, dynamic> j) {
    final game = (j['game_request'] as String?)?.trim() ?? '';
    return TalkAnswer(
      reply: j['reply'] as String,
      light: (j['light'] as String?) ?? 'yellow',
      keepLight: j['keep_light'] == true,
      buzz: j['buzz'] == true,
      end: j['action'] == 'end',
      gameRequest: j['action'] == 'make_game' && game.isNotEmpty ? game : null,
    );
  }
}

/// 서버에 닿지 못함 (Wi-Fi·주소 문제).
class OfflineException implements Exception {
  OfflineException(this.cause);
  final Object cause;
  @override
  String toString() => '서버에 연결할 수 없어요 ($cause)';
}

/// 인터넷 자체가 되는지. 게임 서버에 못 닿았을 때만, 아이폰이 Wi-Fi를 확인할 때
/// 쓰는 Apple 주소에 물어본다 (보내는 정보 없음).
Future<bool> hasInternet({http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final res = await c
        .get(Uri.parse('https://captive.apple.com/hotspot-detect.html'))
        .timeout(const Duration(seconds: 3));
    // 로그인해야 하는 Wi-Fi는 다른 화면을 돌려준다
    return res.statusCode == 200 && res.body.contains('Success');
  } catch (_) {
    return false;
  } finally {
    if (client == null) c.close();
  }
}

/// 서버가 오류를 돌려줌 (`{"ok": false, "error", "hint"}`).
class ServerException implements Exception {
  ServerException(this.status, this.hint, {this.code});
  final int status;
  final String? hint;

  /// 오류 코드 (예: NICKNAME_TAKEN, PROFILE_LIMIT).
  final String? code;
  @override
  String toString() => hint ?? '서버 오류 $status';
}

/// `GET /v1/me` 한 번에 받는 것.
class MeInfo {
  const MeInfo(
      {required this.deviceId,
      required this.profiles,
      required this.balls,
      this.quotaLeft,
      this.dailyLimit});
  final String deviceId;
  final List<Map<String, dynamic>> profiles;
  final List<Map<String, dynamic>> balls;
  final int? quotaLeft;
  final int? dailyLimit;

  factory MeInfo.fromJson(Map<String, dynamic> j) {
    final ai = j['ai'];
    List<Map<String, dynamic>> list(Object? v) => [
          if (v is List)
            for (final e in v)
              if (e is Map) Map<String, dynamic>.from(e)
        ];
    return MeInfo(
      deviceId: '${j['device_id'] ?? ''}',
      profiles: list(j['profiles']),
      balls: list(j['balls']),
      quotaLeft: (j['quota_left'] as num?)?.toInt(),
      dailyLimit: ai is Map ? (ai['daily_limit'] as num?)?.toInt() : null,
    );
  }
}

/// `GET /v1/catalog` (ETag 캐시).
class CatalogResult {
  const CatalogResult(this.notModified, this.etag, this.rules, this.raw);
  final bool notModified;
  final String? etag;
  final List<Rule> rules;

  /// 저장용 원문 (304가 아닐 때).
  final String? raw;
}

/// Mac에서 도는 Python 서버의 `/v1` API (백엔드 설계 v3 §5).
class ApiClient implements VisionJudge {
  ApiClient(String baseUrl,
      {this.deviceId = '', this.appVersion = '1.0.0', http.Client? client})
      : base = normalizeBase(baseUrl),
        _http = client ?? http.Client();

  static const prefix = '/v1';

  final String base;
  final http.Client _http;

  /// 모든 요청에 `X-Device-Id`.
  final String deviceId;
  final String appVersion;
  Map<String, String> get _h => {
        if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
        'X-App-Version': appVersion,
      };

  static String normalizeBase(String url) {
    var u = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (u.isNotEmpty && !u.startsWith('http')) u = 'http://$u';
    return u;
  }

  Uri u(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$base$prefix$path');
    return query == null || query.isEmpty
        ? uri
        : uri.replace(queryParameters: query);
  }

  Future<http.Response> _send(
      Future<http.Response> req, Duration timeout) async {
    try {
      return await req.timeout(timeout);
    } on TimeoutException catch (e) {
      throw OfflineException(e);
    } on http.ClientException catch (e) {
      throw OfflineException(e);
    } catch (e) {
      // SocketException 등 (dart:io를 안 쓰려고 한데 묶음)
      throw OfflineException(e);
    }
  }

  Future<Map<String, dynamic>> _json(
      Future<http.Response> req, Duration timeout) async {
    final res = await _send(req, timeout);
    Map<String, dynamic>? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (res.statusCode >= 300 || body == null) {
      throw ServerException(res.statusCode, body?['hint'] as String?,
          code: body?['error'] as String?);
    }
    return body;
  }

  static const _short = Duration(seconds: 6);

  Future<Map<String, dynamic>> getJson(String path, [Map<String, String>? q]) =>
      _json(_http.get(u(path, q), headers: _h), _short);

  Future<Map<String, dynamic>> _body(String method, String path, Object body,
          {Duration timeout = _short}) =>
      _json(
          _http
              .send(http.Request(method, u(path))
                ..headers.addAll({..._h, 'Content-Type': 'application/json'})
                ..body = jsonEncode(body))
              .then(http.Response.fromStream),
          timeout);

  Future<Map<String, dynamic>> postJson(String path, Object body,
          {Duration timeout = _short}) =>
      _body('POST', path, body, timeout: timeout);
  Future<Map<String, dynamic>> patchJson(String path, Object body) =>
      _body('PATCH', path, body);
  Future<Map<String, dynamic>> deleteJson(String path) =>
      _json(_http.delete(u(path), headers: _h), _short);

  Future<bool> health() async {
    try {
      await _json(
          _http.get(u('/health'), headers: _h), const Duration(seconds: 3));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<MeInfo> me() async => MeInfo.fromJson(await getJson('/me'));

  Future<CatalogResult> catalog({String? etag}) async {
    final res = await _send(
        _http.get(u('/catalog'),
            headers: {..._h, if (etag != null) 'If-None-Match': etag}),
        _short);
    if (res.statusCode == 304) return CatalogResult(true, etag, const [], null);
    if (res.statusCode != 200) throw ServerException(res.statusCode, null);
    final raw = utf8.decode(res.bodyBytes);
    return CatalogResult(false, res.headers['etag'], parseCatalog(raw), raw);
  }

  /// 카탈로그 JSON → 규칙 (sort 순서, 앱이 못 읽는 규칙은 건너뜀).
  static List<Rule> parseCatalog(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final games = [
      for (final g in (j['games'] as List? ?? const []))
        if (g is Map) g
    ]..sort((a, b) =>
        ((a['sort'] as num?) ?? 0).compareTo((b['sort'] as num?) ?? 0));
    final out = <Rule>[];
    for (final g in games) {
      try {
        out.add(Rule.fromJson(Map<String, dynamic>.from(g['rule'] as Map)));
      } catch (_) {}
    }
    return out;
  }

  /// 연결될 때마다 공 등록·갱신.
  Future<Map<String, dynamic>> putBall(String chipId,
      {String? bleName, String? nickname, String? fwVersion, int? battery}) async {
    final j = await _body('PUT', '/balls/${Uri.encodeComponent(chipId)}', {
      if (bleName != null) 'ble_name': bleName,
      if (nickname != null) 'nickname': nickname,
      if (fwVersion != null) 'fw_version': fwVersion,
      if (battery != null) 'last_battery': battery,
    });
    return Map<String, dynamic>.from(j['ball'] as Map);
  }

  @override
  Future<JudgeResult> judge(List<int> jpeg,
      {required String mat, required String ball}) async {
    final req = http.MultipartRequest('POST', u('/vision/judge'))
      ..headers.addAll(_h)
      ..fields['mat'] = mat
      ..fields['ball'] = ball
      ..files.add(
          http.MultipartFile.fromBytes('image', jpeg, filename: 'shot.jpg'));
    final j = await _json(_http.send(req).then(http.Response.fromStream),
        const Duration(seconds: 20));
    return JudgeResult.fromJson(j);
  }

  /// §3-3b. 긴 변 640px 이하 JPEG.
  Future<TrackResult> track(List<int> jpeg,
      {required String mat, required String ball}) async {
    final req = http.MultipartRequest('POST', u('/vision/track'))
      ..headers.addAll(_h)
      ..fields['mat'] = mat
      ..fields['ball'] = ball
      ..files.add(
          http.MultipartFile.fromBytes('image', jpeg, filename: 'frame.jpg'));
    return TrackResult.fromJson(await _json(
        _http.send(req).then(http.Response.fromStream),
        const Duration(seconds: 4)));
  }

  Future<MatDef> mat(String id) async =>
      MatDef.fromJson(await getJson('/mats/$id.json'));

  Uri matPdf(String id) => u('/mats/$id.pdf');

  /// 공이랑 이야기. [lines]는 오래된 말부터, 마지막은 아이 말.
  Future<TalkAnswer> talk(List<TalkLine> lines,
      {int? battery, bool? charging}) async {
    final j = await postJson(
        '/chat',
        {
          'lines': [
            for (final l in lines)
              {'who': l.child ? 'child' : 'ball', 'text': l.text}
          ],
          if (battery != null) 'battery': battery,
          if (charging != null) 'charging': charging,
        },
        timeout: const Duration(seconds: 25));
    return TalkAnswer.fromJson(j);
  }

  /// 말로 게임 만들기. 서버가 준 규칙도 앱에서 다시 검사한다.
  Future<GeneratedRule> generateRule(String request,
      {required int players,
      required int balls,
      required bool hasCamera,
      List<String> profileIds = const []}) async {
    final j = await postJson(
        '/rules/generate',
        {
          'request': request,
          'players': players,
          'balls': balls,
          'has_camera': hasCamera,
          'profile_ids': profileIds,
        },
        timeout: const Duration(seconds: 40));
    return GeneratedRule(
      Rule.fromJson(Map<String, dynamic>.from(j['rule'] as Map)),
      (j['explain'] as String?) ?? '',
      source: j['source'] as String?,
      quotaLeft: (j['quota_left'] as num?)?.toInt(),
    );
  }

  /// 말로 고치기. AI는 값·문구만 바꾼다.
  Future<GeneratedRule> editRule(Rule rule, String request,
      {required bool hasCamera, String? profileId}) async {
    final j = await postJson(
        '/rules/edit',
        {
          'rule': rule.json,
          'request': request,
          'has_camera': hasCamera,
          if (profileId != null) 'profile_id': profileId,
        },
        timeout: const Duration(seconds: 40));
    return GeneratedRule(
      Rule.fromJson(Map<String, dynamic>.from(j['rule'] as Map)),
      (j['explain'] as String?) ?? '',
      changes: RuleChange.listFromJson(j['changes']),
      source: j['source'] as String?,
      quotaLeft: (j['quota_left'] as num?)?.toInt(),
    );
  }
}
