import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ball_link.dart';
import 'ble_ball.dart';
import 'virtual_ball.dart';

/// 공 A·B 두 자리를 관리한다. 실제 공이든 가상 공이든 같은 자리에 들어간다.
class BallManager extends ChangeNotifier {
  static const slots = ['A', 'B'];

  final _links = <String, BallLink>{};
  final _subs = <String, StreamSubscription<void>>{};

  /// 저절로 끊긴 공을 다시 이어 보는 사이 쉬는 시간.
  Duration rejoinDelay = const Duration(seconds: 2);

  /// 연결·끊김·공이 다시 켜짐을 한 줄씩 알려 준다 (문제 찾기용 기록).
  void Function(String note)? onNote;

  List<ScanResult> scanResults = [];
  bool scanning = false;
  String? error;

  BallLink? link(String slot) => _links[slot];
  List<BallLink> get connected =>
      [for (final s in slots) if (_maybe(s) case final l?) l];
  BallLink? _maybe(String s) {
    final l = _links[s];
    return l != null && l.state == LinkState.connected ? l : null;
  }

  bool get hasVirtual => connected.any((l) => l.isVirtual);

  /// 광고 이름이 `SmartBall-`로 시작하는 기기를 찾는다.
  Future<void> scan() async {
    error = null;
    scanResults = [];
    scanning = true;
    notifyListeners();
    StreamSubscription<List<ScanResult>>? sub;
    try {
      if (await FlutterBluePlus.isSupported == false) {
        throw StateError('이 기기는 블루투스를 지원하지 않아요');
      }
      await FlutterBluePlus.adapterState
          .where((s) => s == BluetoothAdapterState.on)
          .first
          .timeout(const Duration(seconds: 5),
              onTimeout: () =>
                  throw StateError('블루투스를 켜 주세요'));
      sub = FlutterBluePlus.scanResults.listen((results) {
        scanResults = newBalls(results);
        notifyListeners();
      });
      await FlutterBluePlus.startScan(
          withKeywords: ['SmartBall-'], timeout: const Duration(seconds: 8));
      await FlutterBluePlus.isScanning.where((s) => !s).first;
    } catch (e) {
      error = '$e';
    } finally {
      await sub?.cancel();
      scanning = false;
      notifyListeners();
    }
  }

  /// 찾은 기기 중 아직 연결하지 않은 SmartBall. 지난 검색 결과가 다시 와도
  /// 이미 연결된 공이 다른 자리에 한 번 더 들어가지 않게 뺀다.
  @visibleForTesting
  List<ScanResult> newBalls(List<ScanResult> results) {
    final used = {for (final l in connected) l.chipId};
    return [
      for (final r in results)
        if (_nameOf(r).startsWith('SmartBall-') &&
            !used.contains(r.device.remoteId.str))
          r
    ];
  }

  static String _nameOf(ScanResult r) => r.advertisementData.advName.isNotEmpty
      ? r.advertisementData.advName
      : r.device.platformName;

  /// 이름 끝이 B면 B 자리, 아니면 A(예전 `SmartBall-V1` 포함). 자리가 차 있으면 다른 쪽.
  String pickSlot(String name) {
    final preferred = name.endsWith('-B') ? 'B' : 'A';
    if (_maybe(preferred) == null) return preferred;
    return slots.firstWhere((s) => _maybe(s) == null, orElse: () => preferred);
  }

  Future<void> connect(ScanResult r) async {
    error = null;
    if (newBalls([r]).isEmpty) return; // 이미 연결된 공
    if (_rejoining.contains(r.device.remoteId.str)) return; // 이미 다시 잇는 중
    final slot = pickSlot(_nameOf(r));
    try {
      await FlutterBluePlus.stopScan();
      final ball = await BleBall.connect(r.device, slot: slot);
      await _put(ball);
    } catch (e) {
      error = '연결 실패: $e';
      notifyListeners();
    }
  }

  /// 지난번에 쓰던 공을 자리에 넣고, 공이 켜져 있을 때까지 저절로 잇는다.
  Future<void> restore(String slot, {required String id, required String name}) =>
      _put(BleBall.remembered(id: id, name: name, slot: slot));

  /// 저절로 다시 잇는 중인 공 (자리 순서).
  List<BallLink> get rejoining => [
        for (final s in slots)
          if (_links[s] case final l? when l.state == LinkState.connecting) l
      ];

  Future<void> addVirtual(String slot) => _put(VirtualBall(slot: slot));

  @visibleForTesting
  Future<void> put(BallLink link) => _put(link);

  Future<void> remove(String slot) async {
    final old = _links.remove(slot);
    await _subs.remove(slot)?.cancel();
    if (old != null) {
      await old.disconnect();
      await old.close();
    }
    notifyListeners();
  }

  Future<void> _put(BallLink link) async {
    final old = _links[link.slot];
    if (old != null && link.chipId != null && old.chipId == link.chipId) {
      // 같은 공을 다시 이었다. 여기서 disconnect를 부르면 방금 이은 연결이 끊긴다.
      _links.remove(link.slot);
      await _subs.remove(link.slot)?.cancel();
      await old.release();
      await old.close();
    } else {
      await remove(link.slot);
    }
    _links[link.slot] = link;
    var last = link.state;
    var boot = link.status?.boot;
    _noteBoot(link, boot);
    _subs[link.slot] = link.changes.listen((_) {
      if (link.status?.boot != boot) _noteBoot(link, boot = link.status?.boot);
      if (link.state != last) {
        last = link.state;
        if (last == LinkState.disconnected) {
          final sent = link.log
              .lastWhere((l) => l.startsWith('→'), orElse: () => '→ 없음');
          onNote?.call('${link.slot} 끊김 '
              '(${link.dropReason ?? '이유 모름'}, 마지막 명령 $sent)');
          if (link.canReopen) unawaited(_rejoin(link));
        }
      }
      notifyListeners();
    });
    scanResults = newBalls(scanResults);
    onNote?.call(last == LinkState.connected
        ? '${link.slot} 연결됨'
        : '${link.slot} 저절로 잇기 시작');
    notifyListeners();
    // 자리에 넣는 사이에 이미 끊겼거나 지난번 공이면 여기서 바로 잇는다
    if (last == LinkState.disconnected && link.canReopen) {
      unawaited(_rejoin(link, now: true));
    }
  }

  // ---- 저절로 끊긴 공 다시 잇기 ----

  final _rejoining = <String?>{};
  final _boots = <String?, String>{};

  /// 켜질 때마다 바뀌는 번호가 달라졌으면, 공이 그사이 꺼졌다 켜진 것이다.
  void _noteBoot(BallLink l, String? boot) {
    if (boot == null || _boots[l.chipId] == boot) return;
    final before = _boots[l.chipId];
    _boots[l.chipId] = boot;
    final s = l.status;
    final about = '(펌웨어 ${s?.firmware}, 배터리 ${s?.battery ?? '모름'}, '
        '충전 ${s?.power?.name ?? '모름'})';
    onNote?.call(before == null
        ? '${l.slot} 켜진 번호 $boot $about'
        : '${l.slot} 공이 다시 켜짐 $before → $boot $about');
  }

  /// [lost] 자리가 그대로인 동안 될 때까지 다시 잇는다.
  /// 직접 끊거나([remove]) 다른 공이 들어오면 그만둔다.
  Future<void> _rejoin(BallLink lost, {bool now = false}) async {
    if (!_rejoining.add(lost.chipId)) return;
    var mine = true;
    lost.setState(LinkState.connecting); // 화면에 '연결하는 중…'
    try {
      while (identical(_links[lost.slot], lost)) {
        if (!now) await Future<void>.delayed(rejoinDelay);
        now = false;
        if (!identical(_links[lost.slot], lost)) return;
        final BallLink back;
        try {
          back = await lost.reopen();
        } catch (_) {
          continue;
        }
        if (identical(_links[lost.slot], lost)) {
          mine = false; // 곧바로 또 끊겨도 다시 이을 수 있게 자리를 비운다
          _rejoining.remove(lost.chipId);
          await _put(back);
        } else if (connected.any((l) => l.chipId == back.chipId)) {
          await back.release(); // 그사이 찾기로 같은 공이 이어졌다
        } else {
          await back.disconnect();
        }
        return;
      }
    } finally {
      if (mine) _rejoining.remove(lost.chipId);
    }
  }
}
