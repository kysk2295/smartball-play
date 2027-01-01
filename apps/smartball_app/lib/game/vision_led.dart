// 비전 라운드 동안 공 LED를 자홍(PAT,CAPTURE)으로 유지 (명세 §3-3b). 순수 Dart.

import 'dart:async';

import '../protocol/messages.dart';

/// 판정 피드백(OK/FAIL 등)이 빛을 바꾸면 [delay] 뒤에 다시 CAPTURE를 보낸다.
class CaptureKeeper {
  CaptureKeeper(this._send, {this.delay = const Duration(milliseconds: 1500)});

  final void Function(String slot, BallCommand cmd) _send;
  final Duration delay;
  final _timers = <String, Timer>{};
  bool active = false;

  /// 라운드 시작: 처음부터 켜 둔다.
  void start(Iterable<String> slots) {
    active = true;
    for (final s in slots) {
      _send(s, const PatCommand(BallPattern.capture));
    }
  }

  /// 엔진이 보낸 명령을 본다.
  void onSent(String slot, BallCommand cmd) {
    if (!active) return;
    final changesLight = cmd is LedCommand ||
        (cmd is PatCommand &&
            cmd.pattern != BallPattern.capture &&
            cmd.pattern != BallPattern.tick);
    if (!changesLight) {
      if (cmd is PatCommand && cmd.pattern == BallPattern.capture) {
        _timers.remove(slot)?.cancel();
      }
      return;
    }
    _timers.remove(slot)?.cancel();
    _timers[slot] = Timer(delay, () {
      _timers.remove(slot);
      if (active) _send(slot, const PatCommand(BallPattern.capture));
    });
  }

  void stop() {
    active = false;
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }
}
