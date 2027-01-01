import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../game/rule.dart';
import '../../game/rule_changes.dart';
import '../../services/api_client.dart';
import '../../services/app_state.dart';
import '../system_states.dart' show NetWatch;

enum VoicePhase { idle, listening, thinking, card }

/// 홈에 카드로 보여 줄 문제: 서버에 못 닿음(인터넷·서버) · 오늘 만들기 끝 · 마이크 꺼짐.
enum FlowIssue { offline, quota, mic }

/// 홈 무대: 대기 → 듣기 → 생각 → 소개(카드). 말로 고치기도 같은 흐름.
class VoiceFlow extends ChangeNotifier {
  VoicePhase phase = VoicePhase.idle;

  /// 듣는 중 실시간 글자.
  String heard = '';
  final level = ValueNotifier<double>(0);

  /// 생각 단계 0: 알아들음, 1: 규칙 만드는 중, 2: 판정 가능 확인.
  int thinkStep = 0;

  /// 지금 소개 중인 게임.
  Rule? rule;
  String explain = '';
  List<String> chips = const [];
  String? savedId;
  String lastRequest = '';

  /// 말로 고치는 중이면 true (듣기 → /rules/edit).
  bool editing = false;

  /// 홈에 보일 안내 (못 알아들음·서버 없음).
  String? notice;
  bool offline = false;

  /// 카드로 보여 줄 문제 (없으면 null).
  FlowIssue? issue;

  /// 오늘 AI 횟수를 다 썼으면 true (모르면 false).
  bool get quotaOut => (app.quotaLeft.value ?? 1) <= 0;

  /// 음성 인식 준비 (테스트에서 바꿔 끼운다).
  @visibleForTesting
  Future<bool> Function()? sttInit;

  String? _lastEdit; // 다시 해 보기용

  /// 두 번 못 알아들으면 글로 쓰기를 연다.
  int misses = 0;
  bool get suggestTyping => misses >= 2;

  final _stt = SpeechToText();
  bool _sttReady = false;
  bool _finishing = false;
  int _gen = 0; // 취소된 요청 무시용

  void _set(void Function() f) {
    f();
    notifyListeners();
  }

  // ---------------- 듣기 ----------------

  Future<void> startListening({bool edit = false}) async {
    if (phase == VoicePhase.listening) return;
    app.speech.stop();
    if (quotaOut) {
      showIssue(FlowIssue.quota, backToCard: edit);
      return;
    }
    _set(() {
      editing = edit;
      phase = VoicePhase.listening;
      heard = '';
      notice = null;
      issue = null;
      level.value = 0;
    });
    app.ballAll(BallLight.listening);
    _finishing = false;
    try {
      if (!_sttReady && sttInit != null) {
        _sttReady = await sttInit!();
      } else if (!_sttReady) {
        _sttReady =
            await _stt.initialize(onStatus: _onStatus, onError: _onError);
      }
      if (!_sttReady) {
        showIssue(FlowIssue.mic, backToCard: edit);
        return;
      }
      // 소개의 권한 화면이 먼저 initialize했으면 위 콜백이 안 붙으므로 매번 직접 단다
      _stt.statusListener = _onStatus;
      _stt.errorListener = _onError;
      await _stt.listen(
        onResult: (r) {
          _set(() => heard = r.recognizedWords);
          if (r.finalResult) finishListening();
        },
        onSoundLevelChange: (db) {
          // iOS: 대략 -50(조용)~0(큼) dB
          level.value = ((db + 50) / 45).clamp(0.0, 1.0);
        },
        listenOptions: SpeechListenOptions(
          localeId: 'ko_KR',
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(milliseconds: 1500),
          partialResults: true,
          cancelOnError: true,
        ),
      );
    } catch (e) {
      _miss('음성 인식을 시작하지 못했어. 한 번 더 눌러 볼래?');
    }
  }

  void _onStatus(String s) {
    if ((s == 'done' || s == 'notListening') && phase == VoicePhase.listening) {
      finishListening();
    }
  }

  void _onError(SpeechRecognitionError e) {
    if (phase != VoicePhase.listening) return;
    // 듣는 중에 권한이 막히면 카드로
    if (e.errorMsg.contains('permission')) {
      _stt.cancel();
      showIssue(FlowIssue.mic, backToCard: editing);
    } else {
      finishListening();
    }
  }

  void cancelListening() {
    _stt.cancel();
    _gen++;
    app.ballAll(BallLight.off);
    _set(() {
      phase = editing && rule != null ? VoicePhase.card : VoicePhase.idle;
      level.value = 0;
    });
  }

  /// "다 말했어" 또는 1.5초 조용함.
  Future<void> finishListening() async {
    if (_finishing || phase != VoicePhase.listening) return;
    _finishing = true;
    try {
      await _stt.stop();
    } catch (_) {}
    level.value = 0;
    final text = heard.trim();
    if (text.isEmpty) {
      _miss(editing ? '잘 못 들었어. 어떻게 바꿀지 다시 말해 줄래?' : '잘 못 들었어. 다시 말해 줄래?');
      return;
    }
    misses = 0;
    if (editing && rule != null) {
      await _edit(text);
    } else {
      await generate(text);
    }
  }

  void _miss(String msg) {
    app.ballAll(BallLight.off);
    _set(() {
      issue = null;
      misses++;
      notice = suggestTyping ? '$msg\n아니면 글로 써 줘' : msg;
      phase = editing && rule != null ? VoicePhase.card : VoicePhase.idle;
    });
  }

  /// 문제 카드 보여 주기 (듣기·만들기를 멈추고 홈이나 카드로).
  void showIssue(FlowIssue i, {bool backToCard = false}) {
    app.ballAll(BallLight.off);
    _set(() {
      issue = i;
      notice = null;
      offline = i == FlowIssue.offline;
      level.value = 0;
      phase = backToCard && rule != null ? VoicePhase.card : VoicePhase.idle;
      editing = false;
    });
  }

  void clearIssue() => _set(() {
        issue = null;
        offline = false;
      });

  /// 실패한 만들기·고치기 다시 해 보기.
  Future<void> retry() async {
    final edit = _lastEdit;
    if (edit != null && rule != null) {
      await _edit(edit);
    } else if (lastRequest.isNotEmpty) {
      await generate(lastRequest);
    } else {
      clearIssue();
    }
  }

  // ---------------- 생각 ----------------

  Future<void> generate(String request) async {
    lastRequest = request;
    _lastEdit = null;
    if (quotaOut) {
      showIssue(FlowIssue.quota, backToCard: phase == VoicePhase.card);
      return;
    }
    final gen = ++_gen;
    _set(() {
      editing = false;
      heard = request;
      phase = VoicePhase.thinking;
      thinkStep = 1;
      notice = null;
      issue = null;
    });
    app.ballAll(BallLight.thinking);
    final players = guessPlayers(request);
    try {
      final made = await app.api.generateRule(request,
          players: players,
          balls: math.min(2, app.balls.connected.length.clamp(1, 2)),
          hasCamera: true);
      if (gen != _gen) return;
      if (made.quotaLeft != null) app.quotaLeft.value = made.quotaLeft;
      NetWatch.markUp();
      _set(() => thinkStep = 2);
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (gen != _gen) return;
      _showCard(made.rule, made.explain, const [], source: 'ai');
    } catch (e) {
      if (gen != _gen) return;
      await _fail(e);
    }
  }

  Future<void> regenerate() =>
      generate(lastRequest.isEmpty ? (rule?.title ?? '') : lastRequest);

  Future<void> _edit(String request) async {
    final base = rule!;
    _lastEdit = request;
    if (quotaOut) {
      showIssue(FlowIssue.quota, backToCard: true);
      return;
    }
    final gen = ++_gen;
    _set(() {
      phase = VoicePhase.thinking;
      thinkStep = 1;
      notice = null;
      issue = null;
    });
    app.ballAll(BallLight.thinking);
    try {
      final made = await app.api.editRule(base, request, hasCamera: true);
      if (gen != _gen) return;
      if (made.quotaLeft != null) app.quotaLeft.value = made.quotaLeft;
      NetWatch.markUp();
      _set(() => thinkStep = 2);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (gen != _gen) return;
      _showCard(made.rule, made.explain, changeChips(made.changes, made.rule),
          source: 'edit');
    } catch (e) {
      if (gen != _gen) return;
      await _fail(e, backToCard: true);
    }
  }

  Future<void> _fail(Object e, {bool backToCard = false}) async {
    // 서버에 못 닿으면 서버의 기본 규칙 만들기도 못 쓴다 → 카드로 안내
    if (e is OfflineException) {
      final gen = _gen;
      await NetWatch.markDown(); // 인터넷 탓인지 서버 탓인지
      if (gen != _gen) return; // 그사이 그만두거나 새로 시작함
      showIssue(FlowIssue.offline, backToCard: backToCard);
      return;
    }
    // 서버가 "오늘 횟수 끝"이라고 하면
    if (e is ServerException &&
        (e.code ?? '').toUpperCase().contains('QUOTA')) {
      app.quotaLeft.value = 0;
      showIssue(FlowIssue.quota, backToCard: backToCard);
      return;
    }
    app.ballAll(BallLight.off);
    _set(() {
      offline = false;
      issue = null;
      notice = e is ServerException
          ? (e.hint ?? '게임을 못 만들었어. 다르게 말해 줄래?')
          : '게임을 못 만들었어. 다르게 말해 줄래?';
      phase = backToCard && rule != null ? VoicePhase.card : VoicePhase.idle;
    });
  }

  @visibleForTesting
  Future<void> debugFail(Object e, {bool backToCard = false}) =>
      _fail(e, backToCard: backToCard);

  // ---------------- 소개 ----------------

  /// 게임 탭·기록에서 고른 게임도 카드로 보여 준다.
  void showRule(Rule r, {String explain = ''}) =>
      _showCard(r, explain, const [], source: null);

  void _showCard(Rule r, String explain, List<String> chips, {String? source}) {
    _set(() {
      rule = r;
      this.explain = explain;
      this.chips = chips;
      phase = VoicePhase.card;
      offline = false;
      issue = null;
      editing = false;
    });
    _lastEdit = null;
    app.ballAll(BallLight.intro);
    if (!app.demo) unawaited(app.speech.say(r.texts.intro));
    if (source != null && !app.demo) {
      app.games
          .save(r, request: lastRequest, source: source)
          .then((id) => savedId = id)
          .catchError((_) => '');
    }
  }

  void backHome() {
    _gen++;
    app.speech.stop();
    app.ballAll(BallLight.off);
    _set(() {
      phase = VoicePhase.idle;
      editing = false;
      notice = null;
      issue = null;
    });
  }

  /// "우리 셋이야", "넷이서" → 인원.
  static int guessPlayers(String s) {
    if (RegExp(r'넷|4명').hasMatch(s)) return 4;
    if (RegExp(r'셋|세 ?명|3명').hasMatch(s)) return 3;
    if (RegExp(r'혼자|나 ?혼자|1명').hasMatch(s)) return 1;
    return 2;
  }

  @override
  void dispose() {
    _stt.cancel();
    level.dispose();
    super.dispose();
  }
}

/// 홈 무대 하나 (결과 화면의 "말로 바꾸기"가 여기로 돌아온다).
final voiceFlow = VoiceFlow();
