import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../../protocol/messages.dart';
import '../../services/api_client.dart';
import '../../services/app_state.dart';
import 'ears.dart';

enum TalkPhase { rest, listening, thinking, speaking }

/// 공이랑 이야기: 듣기 → 생각 → 말하기를 저절로 되풀이한다.
/// 7초 동안 말이 없으면 쉬고, 공을 누르거나 흔들면 다시 듣는다.
class TalkFlow extends ChangeNotifier {
  TalkFlow({
    Ears? ears,
    Future<TalkAnswer> Function(List<TalkLine> lines)? ask,
    Future<void> Function(String text)? say,
    void Function(BallCommand cmd)? send,
  })  : ears = ears ?? PhoneEars(),
        _ask = ask ?? _askServer,
        _say = say ?? _sayAloud,
        _send = send ?? app.ballAll;

  final Ears ears;
  final Future<TalkAnswer> Function(List<TalkLine>) _ask;
  final Future<void> Function(String) _say;
  final void Function(BallCommand) _send;

  TalkPhase phase = TalkPhase.rest;

  /// 주고받은 말 (이 화면을 닫으면 사라진다).
  final lines = <TalkLine>[];

  /// 듣는 중 실시간 글자.
  String heard = '';
  final level = ValueNotifier<double>(0);

  /// 마이크를 쓸 수 없음.
  bool micOff = false;

  /// 아이가 게임을 하자고 함: 화면이 이 말로 게임 만들기를 시작한다.
  String? gameRequest;

  /// 지금 공의 빛 (화면의 공도 같은 색). 꺼져 있으면 null.
  Color? light;

  String? get lastBall => _last(false);
  String? get lastChild => _last(true);
  String? _last(bool child) =>
      lines.where((l) => l.child == child).lastOrNull?.text;

  /// 한 번에 서버로 보내는 줄 수.
  static const memory = 16;

  static const greetings = [
    '안녕! 나 불렀어? 무슨 이야기 할까?',
    '안녕! 오늘은 어떤 하루였어?',
    '나 여기 있어! 궁금한 거 있어?',
  ];

  static const _cantReach = TalkAnswer(
      reply: '앗, 지금은 연결이 안 되나 봐. 조금 뒤에 다시 이야기하자!', light: 'blue', end: true);

  int _gen = 0; // 그만둔 차례 무시용
  bool _saidBye = false;
  String? _kept; // 아이가 부탁한 빛은 말이 끝나도 그대로 둔다
  Timer? _rainbow, _bump;
  bool _closed = false;

  void _set(void Function() f) {
    if (_closed) return;
    f();
    notifyListeners();
  }

  /// 인사하고 듣기 시작.
  Future<void> open() async {
    final hello = greetings[Random().nextInt(greetings.length)];
    final gen = ++_gen;
    await _speak(TalkAnswer(reply: hello, light: 'yellow', buzz: true));
    if (gen == _gen) await listen();
  }

  Future<void> listen() async {
    if (_closed || phase == TalkPhase.listening) return;
    final gen = ++_gen;
    _saidBye = false;
    unawaited(app.speech.stop());
    _set(() {
      phase = TalkPhase.listening;
      heard = '';
      micOff = false;
      level.value = 0;
    });
    _shine(_kept ?? 'listen');
    final words = await ears.hear(
      onWords: (w) {
        if (gen == _gen) _set(() => heard = w);
      },
      onLevel: (v) {
        if (gen == _gen && !_closed) level.value = v;
      },
    );
    if (gen != _gen) return;
    if (words == null) {
      _set(() => micOff = true);
      rest();
    } else if (words.isEmpty) {
      rest();
    } else {
      await ask(words);
    }
  }

  /// "다 말했어".
  void finishListening() => unawaited(ears.finish());

  /// 아이 말에 답하기 (말하거나 글로 쓴 것).
  Future<void> ask(String text) async {
    final gen = ++_gen;
    ears.cancel();
    unawaited(app.speech.stop());
    _set(() {
      lines.add(
          TalkLine(true, text.length > 300 ? text.substring(0, 300) : text));
      phase = TalkPhase.thinking;
      heard = '';
      micOff = false;
    });
    _shine(_kept ?? 'think');
    TalkAnswer a;
    try {
      a = await _ask(lines.sublist(max(0, lines.length - memory)));
    } catch (_) {
      a = _cantReach;
    }
    if (gen != _gen) return;
    if (a.keepLight) _kept = a.light;
    await _speak(a);
    if (gen != _gen) return;
    if (a.gameRequest case final g?) {
      _set(() {
        phase = TalkPhase.rest;
        gameRequest = g;
      });
    } else if (a.end) {
      rest();
      _saidBye = true;
    } else {
      await listen();
    }
  }

  Future<void> _speak(TalkAnswer a) async {
    _set(() {
      phase = TalkPhase.speaking;
      lines.add(TalkLine(false, a.reply));
    });
    _shine(a.keepLight ? a.light : _kept ?? a.light);
    if (a.buzz) _send(const VibCommand(180));
    await _say(a.reply);
  }

  /// 공이 부딪혔다고 알려 줄 때. 살살 흔들면 공은 "흔들림" 대신 이것을 0.5초쯤마다 보내므로,
  /// 잇달아 두 번이면 흔든 것으로 본다. 한 번뿐이면 내려놓은 것일 수 있다.
  void onBump() {
    final again = _bump?.isActive ?? false;
    _bump?.cancel();
    _bump = again ? null : Timer(const Duration(milliseconds: 1200), () {});
    if (again) onShake();
  }

  /// 공을 흔들면: 쉬는 중일 때만 다시 듣는다. 잘 가라고 인사한 뒤에는 눌러야 한다.
  void onShake() {
    if (phase == TalkPhase.rest &&
        !_saidBye &&
        !micOff &&
        gameRequest == null) {
      unawaited(listen());
    }
  }

  /// 듣기·말하기를 멈추고 쉰다.
  void rest() {
    _gen++;
    ears.cancel();
    unawaited(app.speech.stop());
    _shine(_kept ?? 'off');
    _set(() {
      phase = TalkPhase.rest;
      heard = '';
      level.value = 0;
    });
  }

  // ---------------- 빛 ----------------

  static const _leds = {
    'listen': BallLight.listening,
    'think': BallLight.thinking,
    'red': LedCommand(255, 25, 15),
    'orange': LedCommand(255, 100, 0),
    'yellow': LedCommand(255, 180, 20),
    'green': LedCommand(20, 220, 80),
    'blue': LedCommand(0, 90, 255),
    'purple': LedCommand(140, 60, 255),
    'pink': LedCommand(255, 60, 140),
    'white': LedCommand(200, 200, 200),
  };
  static const _rainbowColors = [
    'red', 'orange', 'yellow', 'green', 'blue', 'purple' //
  ];

  void _shine(String name) {
    _rainbow?.cancel();
    if (name != 'rainbow') return _led(name);
    var i = 0;
    _led(_rainbowColors.first);
    _rainbow = Timer.periodic(const Duration(milliseconds: 600),
        (_) => _led(_rainbowColors[++i % _rainbowColors.length]));
  }

  void _led(String name) {
    final c = _leds[name];
    _send(c ?? BallLight.off);
    _set(() => light = c == null ? null : Color.fromARGB(255, c.r, c.g, c.b));
  }

  /// 이야기 끝: 듣기·말하기·빛을 모두 끈다. 그 뒤로는 공에 아무것도 보내지 않는다
  /// (이어서 시작한 게임 만들기의 빛과 목소리를 건드리지 않게).
  void close() {
    if (_closed) return;
    _gen++;
    _closed = true;
    _rainbow?.cancel();
    _bump?.cancel();
    ears.cancel();
    unawaited(app.speech.stop());
    _send(BallLight.off);
  }

  @override
  void dispose() {
    close();
    level.dispose();
    super.dispose();
  }
}

Future<TalkAnswer> _askServer(List<TalkLine> lines) {
  final st = app.balls.connected.firstOrNull?.status;
  final bat = st?.battery;
  return app.api.talk(lines,
      battery: bat == null || bat < 0 ? null : bat,
      charging:
          bat == null || bat < 0 ? null : st?.power == BallPower.charging);
}

/// 소리를 꺼 두었으면 글을 읽을 만큼 기다린다.
Future<void> _sayAloud(String text) => app.settings.sound
    ? app.speech.say(text, limit: const Duration(seconds: 30))
    : Future<void>.delayed(Duration(milliseconds: 1200 + 90 * text.length));
