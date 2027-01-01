import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ball_link.dart';

/// 공 스피커로 보내는 음성: 16 kHz 모노 PCM → IMA ADPCM 묶음.
/// 묶음 모양은 펌웨어 SoundStream.h와 같다. 묶음마다 풀기 상태가 들어 있어 하나를 잃어도 잠깐만 끊긴다.
const ballVoiceRate = 16000;

const _start = 0, _data = 1, _end = 2, _header = 5;

const _step = <int>[
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, //
  45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190,
  209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724,
  796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272,
  2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132,
  7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500,
  20350, 22385, 24623, 27086, 29794, 32767,
];
const _index = <int>[-1, -1, -1, -1, 2, 4, 6, 8];

class Adpcm {
  int pred = 0, index = 0;

  int encode(int sample) {
    var diff = sample - pred;
    var code = 0;
    if (diff < 0) {
      code = 8;
      diff = -diff;
    }
    var step = _step[index];
    if (diff >= step) {
      code |= 4;
      diff -= step;
    }
    step >>= 1;
    if (diff >= step) {
      code |= 2;
      diff -= step;
    }
    step >>= 1;
    if (diff >= step) code |= 1;
    decode(code);
    return code;
  }

  int decode(int code) {
    final step = _step[index];
    var d = step >> 3;
    if (code & 1 != 0) d += step >> 2;
    if (code & 2 != 0) d += step >> 1;
    if (code & 4 != 0) d += step;
    pred = (code & 8 != 0 ? pred - d : pred + d).clamp(-32768, 32767);
    index = (index + _index[code & 7]).clamp(0, 88);
    return pred;
  }
}

/// 16 mm 스피커로 들리게 다듬는다. 이 스피커는 낮은 소리를 거의 못 내는데 목소리 힘은 대부분
/// 낮은 쪽에 있다. 낮은 소리를 줄이고, 높은 소리를 키우고, 꼭대기를 자르지 않은 채 크기를 고르게 한다.
/// 스피커 한도(1 W) 바로 아래인 약 0.95 W까지 쓴다. 못 내는 낮은 소리에 쓰던 힘을 높은 소리로 돌려,
/// 모의로 전(0.56 W)보다 귀에 6 dB 크고, 소음을 섞어도 말 알아듣기는 그대로였다. 진짜 공에서 잘 들림을 확인.
/// 맥 촬영 도구(tools/ball_show/voice.swift)와 같은 값이다.
Int16List forSmallSpeaker(Int16List pcm) {
  final n = pcm.length;
  final y = Float64List(n);
  for (var i = 0; i < n; i++) {
    y[i] = pcm[i] / 32768;
  }
  _highPass(y, 800, (v, h) => h);
  _highPass(y, 800, (v, h) => h);
  _highPass(y, 2000, (v, h) => v + 8 * h);
  // 위상을 흩어 뾰족한 꼭대기를 낮춘다. 귀에는 같은 소리로 들린다.
  for (var k = 0; k < 4; k++) {
    _spread(y, 900);
  }
  final top = y.fold<double>(0, (m, v) => math.max(m, v.abs()));
  if (top == 0) return pcm;

  // 크기 고르게: 작은 소리는 최대 14배, 거의 안 들리는 잡음은 그대로.
  var power = 0.0;
  for (var i = 0; i < n; i++) {
    final v = y[i] / top;
    power += 0.008 * (v * v - power);
    final size = math.sqrt(power);
    final g = math.min(math.min(14.0, 1.2 / (size + 1e-6)),
        math.max(1.0, 14 * size / 0.02));
    y[i] = v * g;
  }

  // 꼭대기가 오기 직전에 미리 줄인 뒤, 다시 키워 남은 꼭대기를 자른다.
  // 덜 거칠게 하려면 drive를 1로 (약 0.5 W). 더 키우면 스피커 한도를 넘는다.
  const ceiling = 1.0, look = 12, recover = 0.05, drive = 2.84;
  final hold = Float64List(n + look);
  var g = 1.0;
  for (var i = 0; i < n + look; i++) {
    // i 뒤로 look개 안에서 가장 많이 줄여야 하는 만큼
    var need = 1.0;
    for (var k = math.max(0, i - look); k <= i && k < n; k++) {
      need = math.min(need, ceiling / math.max(y[k].abs(), 1e-9));
    }
    g = need < g ? need : g + (need - g) * recover;
    hold[i] = g;
  }
  final out = Int16List(n);
  var sum = 0.0;
  for (var i = 0; i < look; i++) {
    sum += hold[i];
  }
  for (var i = 0; i < n; i++) {
    sum += hold[i + look];
    out[i] =
        (drive * y[i] * sum / (look + 1) * 32767).round().clamp(-32767, 32767);
    sum -= hold[i];
  }
  return out;
}

void _highPass(
    Float64List y, double hz, double Function(double v, double high) mix) {
  final k = math.exp(-2 * math.pi * hz / ballVoiceRate);
  var last = 0.0, h = 0.0;
  for (var i = 0; i < y.length; i++) {
    h = k * (h + y[i] - last);
    last = y[i];
    y[i] = mix(last, h);
  }
}

void _spread(Float64List y, double hz) {
  final t = math.tan(math.pi * hz / ballVoiceRate);
  final a = (t - 1) / (t + 1);
  var x1 = 0.0, y1 = 0.0;
  for (var i = 0; i < y.length; i++) {
    final v = y[i];
    y1 = a * v + x1 - a * y1;
    x1 = v;
    y[i] = y1;
  }
}

/// 폰이 빈 소리를 만들었는지.
bool isSilent(Int16List pcm) => pcm.every((s) => s.abs() < 100);

/// 데이터 묶음들. [maxBytes]는 한 번에 쓸 수 있는 크기.
List<Uint8List> voicePackets(Int16List pcm, {int maxBytes = 182}) {
  final perPacket = (maxBytes - _header) * 2;
  final enc = Adpcm();
  final out = <Uint8List>[];
  for (var at = 0; at < pcm.length; at += perPacket) {
    final n = math.min(perPacket, pcm.length - at);
    final p = Uint8List(_header + (n + 1) ~/ 2);
    p[0] = _data;
    p[1] = out.length & 0xFF;
    p[2] = enc.pred & 0xFF;
    p[3] = (enc.pred >> 8) & 0xFF;
    p[4] = enc.index;
    for (var i = 0; i < n; i++) {
      p[_header + i ~/ 2] |= enc.encode(pcm[at + i]) << (i.isOdd ? 4 : 0);
    }
    out.add(p);
  }
  return out;
}

/// 공 하나로 음성을 틀고, 다 나올 때까지 기다린다.
class BallVoice {
  BallVoice({this.stopwatch = Stopwatch.new});

  /// 시험에서 가짜 시계로 바꾼다.
  final Stopwatch Function() stopwatch;

  int _turn = 0;
  BallLink? _on;

  /// 공 안 버퍼(약 5초)가 넘치지 않게 이만큼만 앞서 보낸다.
  static const lead = Duration(milliseconds: 2500);

  /// 끝까지 틀었으면 true, 중간에 멈췄으면 false. 보내기에 실패하면 예외.
  Future<bool> play(BallLink ball, Int16List pcm) async {
    final turn = ++_turn;
    _on = ball;
    final max = ball.audioBytes;
    final packets = voicePackets(pcm, maxBytes: max);
    final perPacket = Duration(
        microseconds: (max - _header) * 2 * 1000000 ~/ ballVoiceRate);
    await ball.writeAudio(Uint8List.fromList([_start]));
    final clock = stopwatch()..start();
    for (var i = 0; i < packets.length; i++) {
      final ahead = perPacket * i - clock.elapsed - lead;
      if (ahead > Duration.zero) await Future<void>.delayed(ahead);
      if (turn != _turn) return false;
      await ball.writeAudio(packets[i]);
    }
    if (turn != _turn) return false;
    await ball.writeAudio(Uint8List.fromList([_end]));
    final left = Duration(
            microseconds: pcm.length * 1000000 ~/ ballVoiceRate) +
        const Duration(milliseconds: 400) -
        clock.elapsed;
    if (left > Duration.zero) await Future<void>.delayed(left);
    if (turn != _turn) return false;
    _on = null;
    return true;
  }

  /// 바로 조용히 한다.
  Future<void> stop() async {
    _turn++;
    final ball = _on;
    _on = null;
    if (ball == null || ball.state != LinkState.connected) return;
    try {
      await ball.writeAudio(Uint8List.fromList([_start]));
      await ball.writeAudio(Uint8List.fromList([_end]));
    } catch (_) {}
  }
}
