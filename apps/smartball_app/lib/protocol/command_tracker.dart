import 'dart:async';

enum AckResult { ok, err, timeout, notSent }

/// 명령 id(1~99 순환 — 가장 긴 `C,99,LED,255,255,255`가 20바이트)를 나눠 주고 `A,<id>,...` 응답을 기다린다 (§1-2).
class CommandTracker {
  CommandTracker({this.timeout = const Duration(seconds: 2)});

  final Duration timeout;
  static const maxId = 99; // 공은 100 이상을 거부한다
  int _next = 1;
  final _pending = <int, Completer<AckResult>>{};
  final _timers = <int, Timer>{};

  int get pendingCount => _pending.length;

  int nextId() {
    final id = _next;
    _next = _next >= maxId ? 1 : _next + 1;
    return id;
  }

  /// [id]의 응답을 기다린다. [timeout] 안에 안 오면 [AckResult.timeout].
  Future<AckResult> wait(int id) {
    _finish(id, AckResult.timeout); // 같은 id가 아직 남아 있으면 정리
    final c = Completer<AckResult>();
    _pending[id] = c;
    _timers[id] = Timer(timeout, () => _finish(id, AckResult.timeout));
    return c.future;
  }

  /// 응답을 받았을 때. 기다리던 id면 true.
  bool onAck(int id, bool ok) {
    if (!_pending.containsKey(id)) return false;
    _finish(id, ok ? AckResult.ok : AckResult.err);
    return true;
  }

  void cancelAll() {
    for (final id in _pending.keys.toList()) {
      _finish(id, AckResult.notSent);
    }
  }

  void _finish(int id, AckResult r) {
    _timers.remove(id)?.cancel();
    final c = _pending.remove(id);
    if (c != null && !c.isCompleted) c.complete(r);
  }
}
