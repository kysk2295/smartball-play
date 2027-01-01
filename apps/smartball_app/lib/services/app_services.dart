import 'dart:async';
import 'dart:convert';import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ball/ball_link.dart';
import '../ball/ball_sfx.dart';
import '../ball/ball_voice.dart';
import '../game/rule.dart';
import '../game/session_report.dart' show newUuid;
import '../protocol/messages.dart' show BeepCommand;

/// 기기 안 설정.
class Settings extends ChangeNotifier {
  static const _urlKey = 'server_url';
  static const _virtualKey = 'virtual_ball';
  static const _welcomeKey = 'welcome_done';
  static const _deviceKey = 'device_id';
  static const _introKey = 'intro_done';
  static const _soundKey = 'sound_on';
  static const _ballVoiceKey = 'ball_voice_on';
  static const _hapticKey = 'haptic_on';
  static const _ballNamesKey = 'ball_names_v1';
  static const _lastBallsKey = 'last_balls_v1';

  /// 게임 서버. 직접 띄운 서버 주소로 바꾸거나 설정 → 고급에서 지정한다.
  static const defaultServerUrl =
      'https://smartball.example.com';
  static const _previousDefaultServerUrl =
      'https://old-smartball.example.com';

  String serverUrl = defaultServerUrl;
  bool virtualBall = false;
  bool welcomeDone = false;

  /// 소개 화면(처음 3장)을 봤는지.
  bool introDone = false;

  /// 효과음 · 목소리 (게임 안내 TTS 포함).
  bool sound = true;

  /// 게임 안내 목소리를 폰 대신 공 스피커로.
  bool ballVoice = true;

  /// 누를 때 진동.
  bool haptics = true;

  /// 공 별명: 칩 ID(없으면 자리 A/B) → 이름 ("콩이").
  Map<String, String> ballNames = {};

  /// 마지막으로 연결한 진짜 공: 자리 A/B → (칩 ID, 블루투스 이름).
  /// 앱을 다시 켜면 이 공부터 저절로 잇는다.
  Map<String, (String, String)> lastBalls = {};

  /// 처음 실행 때 만든 무작위 기기 ID (서버 요청마다 X-Device-Id).
  String deviceId = '';

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      deviceId = p.getString(_deviceKey) ?? '';
      if (deviceId.isEmpty) {
        deviceId = newUuid();
        await p.setString(_deviceKey, deviceId);
      }
      final savedServerUrl = p.getString(_urlKey);
      final usesPreviousDefault = savedServerUrl == _previousDefaultServerUrl ||
          savedServerUrl == '$_previousDefaultServerUrl/';
      serverUrl = usesPreviousDefault
          ? defaultServerUrl
          : (savedServerUrl ?? defaultServerUrl);
      virtualBall = p.getBool(_virtualKey) ?? false;
      welcomeDone = p.getBool(_welcomeKey) ?? false;
      introDone = p.getBool(_introKey) ?? false;
      sound = p.getBool(_soundKey) ?? true;
      ballVoice = p.getBool(_ballVoiceKey) ?? true;
      haptics = p.getBool(_hapticKey) ?? true;
      final raw = p.getString(_ballNamesKey);
      ballNames = raw == null
          ? {}
          : Map<String, String>.from(jsonDecode(raw) as Map);
      final last = p.getString(_lastBallsKey);
      lastBalls = {
        if (last != null)
          for (final e in (jsonDecode(last) as Map).entries)
            e.key as String: (e.value[0] as String, e.value[1] as String)
      };
      // 공을 기억하기 전 버전에서 온 폰: 이름 붙인 공이 하나면 그 공이다
      final named = [
        for (final k in ballNames.keys)
          if (!k.startsWith('slot:')) k
      ];
      if (last == null && named.length == 1) {
        lastBalls = {'A': (named.single, 'SmartBall-A')};
        await _saveLastBalls();
      }
    } catch (_) {}
  }

  Future<void> setServerUrl(String url) async {
    serverUrl = url.trim();
    notifyListeners();
    (await SharedPreferences.getInstance()).setString(_urlKey, serverUrl);
  }

  Future<void> setVirtualBall(bool v) async {
    virtualBall = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_virtualKey, v);
  }

  Future<void> setWelcomeDone() async {
    welcomeDone = true;
    (await SharedPreferences.getInstance()).setBool(_welcomeKey, true);
  }

  Future<void> setIntroDone() async {
    introDone = true;
    (await SharedPreferences.getInstance()).setBool(_introKey, true);
  }

  Future<void> setSound(bool v) async {
    sound = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_soundKey, v);
  }

  Future<void> setBallVoice(bool v) async {
    ballVoice = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_ballVoiceKey, v);
  }

  Future<void> setHaptics(bool v) async {
    haptics = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_hapticKey, v);
  }

  /// 공 별명 키: 진짜 공은 칩 ID, 가상 공·칩 모름은 자리 ("slot:A").
  static String ballKey({String? chipId, required String slot}) =>
      chipId ?? 'slot:$slot';

  /// 공 별명. 없으면 null (화면은 "공 A"로).
  String? ballNameOf({String? chipId, required String slot}) =>
      ballNames[ballKey(chipId: chipId, slot: slot)];

  Future<void> setBallName(
      {String? chipId, required String slot, required String name}) async {
    final k = ballKey(chipId: chipId, slot: slot);
    final n = name.trim();
    if (n.isEmpty) {
      ballNames.remove(k);
    } else {
      ballNames[k] = n;
    }
    notifyListeners();
    (await SharedPreferences.getInstance())
        .setString(_ballNamesKey, jsonEncode(ballNames));
  }

  Future<void> rememberBall(String slot, String id, String name) async {
    if (lastBalls[slot] == (id, name)) return;
    lastBalls.removeWhere((_, b) => b.$1 == id); // 자리를 옮긴 공
    lastBalls[slot] = (id, name);
    await _saveLastBalls();
  }

  Future<void> forgetBall(String slot) async {
    if (lastBalls.remove(slot) != null) await _saveLastBalls();
  }

  Future<void> _saveLastBalls() async =>
      (await SharedPreferences.getInstance()).setString(
          _lastBallsKey,
          jsonEncode({
            for (final e in lastBalls.entries) e.key: [e.value.$1, e.value.$2]
          }));

  /// 처음부터 다시: 이 폰에 저장된 것을 모두 지우고 새 기기 ID로 다시 읽는다.
  Future<void> clearAll() async {
    final p = await SharedPreferences.getInstance();
    await p.clear();
    serverUrl = defaultServerUrl;
    virtualBall = false;
    welcomeDone = false;
    introDone = false;
    sound = true;
    ballVoice = true;
    haptics = true;
    ballNames = {};
    lastBalls = {};
    deviceId = '';
    await load();
    notifyListeners();
  }

  /// 화면에 보일 짧은 주소: 기본 서버면 "기본 서버", 아니면 "192.168.0.23:8000".
  String get shortServer => serverUrl == defaultServerUrl
      ? '기본 서버'
      : serverUrl.replaceFirst(RegExp(r'^https?://'), '');
}

/// 한국어 TTS. 소리를 낼 수 있는 공이 있으면 공 스피커로, 없으면 폰으로 말한다.
class Speech {
  FlutterTts? _tts;
  bool _ready = false;

  /// 말하는 중인지 (화면의 노란 공).
  final speaking = ValueNotifier<bool>(false);

  /// 설정의 "소리" (꺼져 있으면 말하지 않는다).
  bool Function() enabled = () => true;

  /// 말할 공. null이면 폰으로 말한다.
  BallLink? Function() ball = () => null;

  /// 공마다 하나: 새 소리를 틀면 그 공의 앞 소리는 저절로 멈춘다.
  final _voices = Expando<BallVoice>();
  BallVoice _voiceOf(BallLink b) => _voices[b] ??= BallVoice();
  int _turn = 0;

  /// 지금 말소리가 나오는 공 (만드는 중에는 null).
  BallLink? _talkingOn;

  /// 공에서 효과음이 나는 중이면 끝날 때를 알려 준다.
  final _effects = Expando<Future<void>>();
  final _musicOn = <BallLink>{};
  int _musicNo = 0;

  bool _canPlay(BallLink b) =>
      enabled() && b.canSpeak && b.status?.saving != true;

  /// 공에서 효과음을 낸다. 말하는 중이면 작은 소리는 섞고, 큰 소리는 말을 끊는다.
  /// 효과음이 나는 동안 시작된 말은 효과음이 끝난 뒤에 나온다.
  Future<void> effect(BallLink b, Sfx s) async {
    if (!_canPlay(b)) return;
    if (_talkingOn == b) {
      if (s.small) {
        await b.send(BeepCommand(s.hz, 60));
        return;
      }
      _turn++;
      _talkingOn = null;
      speaking.value = false;
    }
    _musicOn.remove(b);
    final f = _play(b, s.pcm);
    _effects[b] = f;
    await f;
    if (identical(_effects[b], f)) _effects[b] = null;
  }

  Future<void> _play(BallLink b, Int16List pcm) async {
    try {
      await _voiceOf(b).play(b, pcm);
    } catch (_) {} // 끊긴 공: 소리 없이 넘어간다
  }

  /// 말과 효과음이 끝나면 [length]가 될 때까지 음악을 튼다.
  Future<void> music(Iterable<BallLink> balls, Duration length) async {
    final no = ++_musicNo;
    final clock = Stopwatch()..start();
    final on = [for (final b in balls) if (_canPlay(b)) b];
    while (speaking.value || on.any((b) => _effects[b] != null)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (no != _musicNo) return;
    }
    final left = length - clock.elapsed;
    if (left < const Duration(milliseconds: 300)) return;
    final pcm = musicFor(left);
    for (final b in on) {
      _musicOn.add(b);
      unawaited(_play(b, pcm).whenComplete(() {
        if (no == _musicNo) _musicOn.remove(b);
      }));
    }
  }

  /// 음악만 멈춘다 (뒤이어 나온 효과음이나 말은 그대로).
  void stopMusic() {
    _musicNo++;
    for (final b in _musicOn) {
      unawaited(_voiceOf(b).stop());
    }
    _musicOn.clear();
  }

  void _hush() {
    final b = _talkingOn;
    _talkingOn = null;
    if (b != null) unawaited(_voiceOf(b).stop());
  }

  static const _maker = MethodChannel('smartball/voice');

  /// 공이 쓰는 목소리 ("유나 · 기본 품질"). 모르면 null.
  static Future<String?> voiceLabel() async {
    try {
      return await _maker.invokeMethod<String>('voice');
    } catch (_) {
      return null;
    }
  }

  /// 글 → 16 kHz 음성 (iOS). 만들 수 없으면 null.
  static Future<Int16List?> _synth(String text) async {
    final b = await _maker.invokeMethod<Uint8List>('synth', text);
    if (b == null || b.length < 2) return null;
    return Int16List.sublistView(Uint8List.fromList(b), 0, b.length & ~1);
  }

  /// 공 스피커로 말한다. 못 했으면 false (폰으로 대신 말할 수 있게).
  Future<bool> sayOnBall(BallLink b, String text) async {
    final turn = ++_turn;
    speaking.value = true;
    try {
      _hush();
      await _tts?.stop();
      final pcm = await _synth(text);
      if (pcm == null || isSilent(pcm)) return false;
      final shaped = forSmallSpeaker(pcm);
      while (turn == _turn && _effects[b] != null) {
        await _effects[b];
      }
      if (turn != _turn) return true;
      _musicOn.remove(b);
      _talkingOn = b;
      await _voiceOf(b).play(b, shaped);
      return true;
    } catch (_) {
      return false;
    } finally {
      if (turn == _turn) {
        _talkingOn = null;
        speaking.value = false;
      }
    }
  }

  Future<FlutterTts?> _init() async {
    if (_ready) return _tts;
    _ready = true;
    try {
      final t = FlutterTts();
      await t.setLanguage('ko-KR');
      await t.setSpeechRate(0.48);
      await t.setPitch(1.08);
      await t.awaitSpeakCompletion(true);
      t.setCompletionHandler(() => speaking.value = false);
      t.setCancelHandler(() => speaking.value = false);
      t.setErrorHandler((_) => speaking.value = false);
      _tts = t;
    } catch (_) {}
    return _tts;
  }

  /// 말하고 끝날 때까지 기다린다 (최대 [limit]).
  Future<void> say(String text,
      {Duration limit = const Duration(seconds: 12)}) async {
    if (text.isEmpty || !enabled()) return;
    final b = ball();
    if (b != null) {
      final said = sayOnBall(b, text);
      final turn = _turn;
      final ok = await said.timeout(limit, onTimeout: () => true);
      if (ok || turn != _turn) return;
    }
    final t = await _init();
    if (t == null) return;
    try {
      await t.stop();
      speaking.value = true;
      await t.speak(text).timeout(limit, onTimeout: () => null);
    } catch (_) {
    } finally {
      speaking.value = false;
    }
  }

  Future<void> stop() async {
    _turn++;
    speaking.value = false;
    _hush();
    stopMusic();
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}

/// 앱에 들어 있는 기본 게임 10개 (docs/spec/games 복사본).
const builtInGameFiles = [
  'shake-10s', 'bomb-pass', 'freeze', 'spin-top', 'egg-delivery', //
  'target-roll', 'curling', 'color-call', 'bingo', 'goal',
];

List<Rule>? _builtInCache;

Future<List<Rule>> loadBuiltInGames() async {
  if (_builtInCache != null) return _builtInCache!;
  final out = <Rule>[];
  for (final f in builtInGameFiles) {
    final s = await rootBundle.loadString('assets/games/$f.json');
    out.add(Rule.fromJson(jsonDecode(s) as Map<String, dynamic>));
  }
  return _builtInCache = out;
}
