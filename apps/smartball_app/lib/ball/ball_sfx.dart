import 'dart:math' as math;
import 'dart:typed_data';

import 'ball_voice.dart' show ballVoiceRate;

/// 공 스피커 효과음. 녹음 파일 없이 만들어 음성과 같은 길로 보낸다 (공 프로그램은 그대로).
/// 16 mm 스피커가 잘 내는 1~4 kHz만 쓴다.
enum Sfx {
  start('시작', 1568),
  good('딩동', 2093),
  win('승리', 2093),
  lose('아쉬움', 1047),
  boom('펑', 1000),
  tick('째깍', 2200),
  count('카운트', 1760),
  freeze('멈춰', 2637),
  shutter('찰칵', 3000),
  whoosh('슝', 1500),
  hello('연결됨', 2093),
  music('음악', 1568);

  const Sfx(this.label, this.hz);
  final String label;

  /// 공이 말하는 중일 때 대신 섞을 짧은 삐 소리 높이.
  final int hz;

  /// 말을 끊지 않는 작은 소리.
  bool get small => this == good || this == tick || this == count;

  static final _made = <Sfx, Int16List>{};

  /// 소리 한 번. [music]은 한 마디(2.4초).
  Int16List get pcm => _made[this] ??= _make(this);
}

/// [length] 동안 되풀이되는 음악.
Int16List musicFor(Duration length) {
  final bar = Sfx.music.pcm;
  final n = length.inMilliseconds * ballVoiceRate ~/ 1000;
  return Int16List.fromList([for (var i = 0; i < n; i++) bar[i % bar.length]]);
}

const _c6 = 1046.5, _d6 = 1174.7, _e6 = 1318.5, _g6 = 1568.0, _a6 = 1760.0;
const _c7 = 2093.0, _e7 = 2637.0, _g7 = 3136.0;

Int16List _make(Sfx s) {
  final t = _Tape();
  switch (s) {
    case Sfx.start:
      t
        ..note(0, _g6, 110)
        ..note(130, _g6, 110)
        ..note(260, _c7, 320);
    case Sfx.good:
      t
        ..note(0, _g6, 80)
        ..note(80, _c7, 170);
    case Sfx.win:
      t
        ..note(0, _c6, 110)
        ..note(110, _e6, 110)
        ..note(220, _g6, 110)
        ..note(330, _c7, 200)
        ..note(530, _g6, 100)
        ..note(630, _c7, 450)
        ..note(630, _e7, 450, level: .5);
    case Sfx.lose:
      t
        ..slide(0, _g6, 1480, 220)
        ..slide(240, 1397, 1319, 220)
        ..slide(480, 1245, 880, 450);
    case Sfx.boom:
      t
        ..noise(0, 900, fade: 5)
        ..slide(0, 2400, 700, 500);
    case Sfx.tick:
      t.note(0, 2200, 45, fade: 6);
    case Sfx.count:
      t.note(0, _a6, 110);
    case Sfx.freeze:
      t
        ..note(0, _e7, 90)
        ..note(100, _c7, 90)
        ..note(200, _e7, 260);
    case Sfx.shutter:
      t
        ..noise(0, 45, fade: 6)
        ..noise(110, 70, fade: 6);
    case Sfx.whoosh:
      t.slide(0, 900, 3200, 330);
    case Sfx.hello:
      t
        ..note(0, _c6, 90)
        ..note(100, _g6, 90)
        ..note(200, _e7, 220);
    case Sfx.music:
      const tune = [_c6, _e6, _g6, _e6, _a6, _g6, _e6, _g6, _d6, _g6, _c7, _g6, _e7, _g7, _e7, _c7];
      for (var i = 0; i < tune.length; i++) {
        t.note(i * 150, tune[i], 140, level: .8);
        if (i.isEven) t.noise(i * 150, 25, level: .4, fade: 6);
      }
      t.end(tune.length * 150);
  }
  // 꼭대기를 눌러 전체를 키운다. 스피커는 1 W까지라 오래 나는 음악은 덜 키운다.
  return t.pcm(
      drive: switch (s) {
    Sfx.boom || Sfx.shutter => 8,
    Sfx.music => 1.5,
    _ => 2.5,
  });
}

/// 소리를 겹쳐 적는 테이프. 시간은 ms.
class _Tape {
  final _v = <double>[];
  final _rnd = math.Random(7);

  static int _at(num ms) => ms * ballVoiceRate ~/ 1000;

  void _add(int from, int n, double level, double fade, double Function(int i) f) {
    end((from + n) * 1000 / ballVoiceRate);
    for (var i = 0; i < n; i++) {
      // 2 ms 만에 켜고, 줄어들다가, 마지막 5 ms에 0으로: 딱 소리가 안 난다
      final env = math.min(1, i / 32) *
          math.exp(-fade * i / n) *
          math.min(1, (n - i) / 80);
      _v[from + i] += f(i) * level * env;
    }
  }

  void note(num at, double hz, num ms, {double level = 1, double fade = 2}) =>
      slide(at, hz, hz, ms, level: level, fade: fade);

  /// [from]에서 [to]로 미끄러지는 음.
  void slide(num at, double from, double to, num ms,
      {double level = 1, double fade = 2}) {
    final n = _at(ms);
    var phase = 0.0;
    _add(_at(at), n, level, fade, (i) {
      phase += 2 * math.pi * from * math.pow(to / from, i / n) / ballVoiceRate;
      return math.sin(phase) + .25 * math.sin(2 * phase);
    });
  }

  void noise(num at, num ms, {double level = 1, double fade = 3}) {
    var last = 0.0;
    _add(_at(at), _at(ms), level, fade, (_) {
      final v = _rnd.nextDouble() * 2 - 1;
      final h = v - .6 * last; // 낮은 소리 줄이기
      last = v;
      return h;
    });
  }

  /// 길이를 적어도 [ms]로.
  void end(num ms) {
    while (_v.length < _at(ms)) {
      _v.add(0);
    }
  }

  Int16List pcm({required double drive}) {
    final m = _v.fold<double>(1e-9, (m, x) => math.max(m, x.abs()));
    for (var i = 0; i < _v.length; i++) {
      final x = _v[i] / m * drive;
      _v[i] = x / (1 + x.abs());
    }
    final top = _v.fold<double>(1e-9, (m, x) => math.max(m, x.abs()));
    return Int16List.fromList(
        [for (final x in _v) (x / top * 32767).round()]);
  }
}
