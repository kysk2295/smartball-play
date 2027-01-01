import 'dart:async';
import 'dart:typed_data';

import '../protocol/command_tracker.dart';
import '../protocol/dedupe.dart';
import '../protocol/messages.dart';

enum LinkState { connecting, connected, disconnected }

/// 공 하나와의 연결. 실제 BLE 공과 가상 공이 같은 모양을 쓴다.
///
/// 하위 클래스는 [writeLine]만 구현하고, 받은 줄은 [handleLine]으로 넘긴다.
/// 해석·중복 제거·응답 추적은 여기서 한 번만 한다.
abstract class BallLink {
  BallLink({required this.slot, required this.name, Duration? ackTimeout})
      : tracker = CommandTracker(
            timeout: ackTimeout ?? const Duration(seconds: 2));

  /// 'A' 또는 'B'.
  final String slot;
  final String name;
  final CommandTracker tracker;
  final deduper = EventDeduper();

  bool get isVirtual;

  /// 서버에 공을 등록할 때 쓰는 고유 값 (가상 공은 null).
  String? get chipId => null;

  LinkState _state = LinkState.connecting;
  LinkState get state => _state;
  StatusMessage? status;

  /// 공이 지금 켜 두고 있는 빛 (꺼짐이면 [LedCommand.isOff]). 모르면 null.
  /// 잠깐 반짝이는 패턴은 끝나면 이 빛으로 돌아오므로 세지 않는다.
  LedCommand? get light => _light;
  LedCommand? _light;
  int _lightNo = 0;

  /// 최근 주고받은 줄 (화면 표시용, 최대 [maxLog]줄).
  final log = <String>[];
  static const maxLog = 40;

  final _events = StreamController<BallEvent>.broadcast();
  final _changes = StreamController<void>.broadcast();

  /// 중복이 걸러진 이벤트.
  Stream<BallEvent> get events => _events.stream;

  /// 상태·로그가 바뀔 때마다.
  Stream<void> get changes => _changes.stream;

  /// 받은 시각(폰 시계)은 앱이 따로 기록한다 (§1-1).
  DateTime? lastEventAt;

  Future<void> writeLine(String line);

  Future<void> disconnect();

  /// 공 스피커로 말할 수 있는지 (펌웨어 4.1부터).
  bool get canSpeak => false;

  /// 음성 묶음 하나의 최대 크기.
  int get audioBytes => 182;

  /// 음성 묶음 하나를 보낸다 (ball_voice.dart).
  Future<void> writeAudio(Uint8List packet) =>
      throw UnsupportedError('소리를 낼 수 없는 공');

  /// 이 객체만 정리한다. 같은 공의 새 연결이 이미 있을 때 쓴다:
  /// [disconnect]를 부르면 기기 연결이 끊겨 새 연결까지 끊어진다.
  Future<void> release() => disconnect();

  /// 저절로 끊긴 뒤 찾기 없이 다시 이을 수 있는지.
  bool get canReopen => false;

  /// 같은 공에 새로 연결한다. 실패하면 예외.
  Future<BallLink> reopen() => throw UnsupportedError('다시 이을 수 없는 공');

  /// 끊긴 이유 (기록용). 모르면 null.
  String? get dropReason => null;

  void setState(LinkState s) {
    _state = s;
    if (s == LinkState.disconnected) {
      tracker.cancelAll();
      deduper.reset();
      _setLight(null);
    }
    if (!_changes.isClosed) _changes.add(null);
  }

  void _setLight(LedCommand? c) {
    _light = c;
    _lightNo++;
  }

  void addLog(String line) {
    log.add(line);
    if (log.length > maxLog) log.removeAt(0);
    if (!_changes.isClosed) _changes.add(null);
  }

  /// 이벤트 특성으로 받은 데이터. 여러 줄이 붙어 와도 나눠 처리한다.
  void handleLine(String raw) {
    for (final line in raw.split('\n')) {
      if (line.trim().isEmpty) continue;
      final BallMessage msg;
      try {
        msg = parseBallMessage(line);
      } on FormatException catch (e) {
        addLog('? ${e.message}');
        continue;
      }
      switch (msg) {
        case BallEvent():
          if (!deduper.accept(msg.seq)) {
            addLog('(중복) ${line.trim()}');
            continue;
          }
          lastEventAt = DateTime.now();
          addLog('← ${line.trim()}');
          if (!_events.isClosed) _events.add(msg);
        case StatusMessage():
          deduper.onBoot(msg.boot);
          status = msg;
          addLog('← ${line.trim()}');
        case AckMessage():
          tracker.onAck(msg.id, msg.ok);
          addLog('← ${line.trim()}');
      }
    }
  }

  /// 명령을 보내고 응답을 기다린다.
  Future<AckResult> send(BallCommand cmd) async {
    if (_state != LinkState.connected) return AckResult.notSent;
    final id = tracker.nextId();
    final line = cmd.encode(id);
    final ack = tracker.wait(id);
    switch (cmd) {
      case LedCommand():
        _setLight(cmd);
      case PatCommand(pattern: BallPattern.capture):
        _setLight(null); // 공마다 다른 색으로 계속 켜져 있다
      case ModeCommand(mode: BallMode.idle):
        _setLight(const LedCommand.off());
      default:
    }
    final lightNo = _lightNo;
    // 공이 못 받았으면 지금 무슨 빛인지 모른다 (그 뒤에 보낸 빛은 그대로 둔다)
    void missed(String why) {
      if (cmd is LedCommand && lightNo == _lightNo) _setLight(null);
      addLog(why);
    }

    addLog('→ $line');
    try {
      await writeLine(line);
    } catch (e) {
      tracker.onAck(id, false);
      missed('! 보내기 실패: $e');
      return AckResult.notSent;
    }
    final r = await ack;
    if (r != AckResult.ok) missed('! $line → ${r.name}');
    return r;
  }

  Future<void> close() async {
    tracker.cancelAll();
    await _events.close();
    await _changes.close();
  }
}
