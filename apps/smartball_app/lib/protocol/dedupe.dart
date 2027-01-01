/// `(boot, seq)`로 같은 이벤트를 한 번만 통과시킨다 (§1-1).
///
/// seq는 0~65535를 돌기 때문에 최근 [window]개만 기억한다.
/// boot는 마지막으로 받은 `S` 메시지의 값이다. 아직 `S`를 못 받았으면 `?`.
class EventDeduper {
  EventDeduper({this.window = 256});

  final int window;
  String _boot = '?';
  final _seen = <int>{}; // 넣은 순서를 기억함

  String get boot => _boot;

  /// 새 `S` 메시지를 받았을 때. boot가 바뀌면(공이 다시 켜짐) 기록을 비운다.
  void onBoot(String boot) {
    if (boot == _boot) return;
    _boot = boot;
    _seen.clear();
  }

  /// 연결이 끊겼다 다시 붙을 때. 다음 `S`가 올 때까지 boot를 모른다.
  void reset() {
    _boot = '?';
    _seen.clear();
  }

  /// 처음 보는 seq면 true(통과), 이미 본 것이면 false(버림).
  bool accept(int seq) {
    if (_seen.contains(seq)) return false;
    _seen.add(seq);
    if (_seen.length > window) _seen.remove(_seen.first);
    return true;
  }
}
