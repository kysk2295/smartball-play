import 'dart:async';
import 'dart:convert';import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ball_link.dart';

/// 명세 v1 §1의 UUID.
class BallUuids {
  static final service = Guid('12345678-1234-5678-1234-56789abcdef0');
  static final event = Guid('12345678-1234-5678-1234-56789abcdef1');
  static final command = Guid('12345678-1234-5678-1234-56789abcdef2');
  static final audio = Guid('12345678-1234-5678-1234-56789abcdef3');
}

/// 실제 BLE 공.
class BleBall extends BallLink {
  BleBall._(this.device, {required super.slot, required super.name});

  final BluetoothDevice device;
  BluetoothCharacteristic? _cmd, _audio;
  StreamSubscription<List<int>>? _valueSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;

  @override
  bool get isVirtual => false;

  /// iOS BLE 식별자 (이 폰에서 이 공마다 고정).
  @override
  String? get chipId => device.remoteId.str;

  /// 지난번에 쓰던 공. 아직 끊긴 상태라 자리에 넣으면 저절로 잇는다.
  factory BleBall.remembered(
      {required String id, required String name, required String slot}) {
    final ball = BleBall._(BluetoothDevice.fromId(id), slot: slot, name: name);
    ball.setState(LinkState.disconnected);
    return ball;
  }

  /// 연결하고 이벤트 알림을 켠다. 실패하면 예외.
  static Future<BleBall> connect(BluetoothDevice device,
      {required String slot, String? knownName}) async {
    final name = knownName ??
        (device.advName.isNotEmpty ? device.advName : device.platformName);
    final ball = BleBall._(device, slot: slot, name: name);
    try {
      await ball._open();
    } catch (_) {
      await ball.disconnect();
      rethrow;
    }
    return ball;
  }

  Future<void> _open() async {
    // 앱을 막 켰거나 블루투스가 꺼져 있으면 켜질 때까지 잠깐 기다린다
    await FlutterBluePlus.adapterState
        .where((s) => s == BluetoothAdapterState.on)
        .first
        .timeout(const Duration(seconds: 10));
    // 학생 시제품(교육용)이라 nonprofit 라이선스.
    await device.connect(
        license: License.nonprofit, timeout: const Duration(seconds: 15));
    _connSub = device.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected) {
        // 끊긴 객체는 그만 듣는다: 다시 잇기가 한 번 실패할 때마다 같은 기기의
        // 끊김이 또 와서 '연결하는 중'이 '연결 안 됨'으로 바뀌었다
        unawaited(_connSub?.cancel());
        setState(LinkState.disconnected);
      }
    });
    final services = await device.discoverServices();
    final svc = services.where((s) => s.uuid == BallUuids.service).firstOrNull;
    if (svc == null) throw StateError('SmartBall 서비스를 못 찾음');
    BluetoothCharacteristic? find(Guid id) =>
        svc.characteristics.where((c) => c.uuid == id).firstOrNull;
    final evt = find(BallUuids.event);
    _cmd = find(BallUuids.command);
    _audio = find(BallUuids.audio); // 예전 펌웨어에는 없다
    if (evt == null || _cmd == null) throw StateError('SmartBall 특성을 못 찾음');

    _valueSub = evt.onValueReceived.listen(
        (bytes) => handleLine(ascii.decode(bytes, allowInvalid: true)));
    device.cancelWhenDisconnected(_valueSub!);
    await evt.setNotifyValue(true);
    setState(LinkState.connected);
  }

  @override
  Future<void> writeLine(String line) async {
    final c = _cmd;
    if (c == null) throw StateError('연결 안 됨');
    await c.write(ascii.encode(line), withoutResponse: false);
  }

  @override
  bool get canSpeak => _audio != null && state == LinkState.connected;

  @override
  int get audioBytes => (device.mtuNow - 3).clamp(20, 182);

  @override
  Future<void> writeAudio(Uint8List packet) async {
    final c = _audio;
    if (c == null) throw StateError('소리를 낼 수 없는 공');
    await c.write(packet, withoutResponse: true);
  }

  @override
  Future<void> disconnect() async {
    await _valueSub?.cancel();
    await _connSub?.cancel();
    try {
      await device.disconnect();
    } catch (_) {}
    setState(LinkState.disconnected);
  }

  @override
  Future<void> release() async {
    await _valueSub?.cancel();
    await _connSub?.cancel();
    _cmd = null;
    _audio = null;
    setState(LinkState.disconnected);
  }

  @override
  bool get canReopen => true;

  @override
  Future<BallLink> reopen() =>
      connect(device, slot: slot, knownName: name.isEmpty ? null : name);

  @override
  String? get dropReason {
    final r = device.disconnectReason;
    return r == null ? null : '${r.code} ${r.description}';
  }
}
