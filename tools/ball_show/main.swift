// BallShow: 영상 촬영용으로 맥에서 공의 빛·진동·소리를 장면대로 튼다.
// 공과 이어 둔 채 조종 파일에 적힌 장면 이름을 읽어 실행한다. 쓰는 법은 show.sh.
import CoreBluetooth
import Foundation

let service = CBUUID(string: "12345678-1234-5678-1234-56789ABCDEF0")
let eventId = CBUUID(string: "12345678-1234-5678-1234-56789ABCDEF1")
let commandId = CBUUID(string: "12345678-1234-5678-1234-56789ABCDEF2")
let audioId = CBUUID(string: "12345678-1234-5678-1234-56789ABCDEF3")
let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()
let ballName = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "SmartBall-A"
/// 이야기에 대답해 주는 서버 (show.sh가 앱에 적힌 주소를 넘겨 준다).
let serverUrl = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "http://localhost:8000"

struct RGB { var r = 0.0, g = 0.0, b = 0.0 }  // 눈에 보이는 밝기 0~1

func hsv(_ h: Double, _ v: Double = 1) -> RGB {
  let x = (h - floor(h)) * 6, f = x - floor(x)
  switch Int(x) % 6 {
  case 0: return RGB(r: v, g: v * f, b: 0)
  case 1: return RGB(r: v * (1 - f), g: v, b: 0)
  case 2: return RGB(r: 0, g: v, b: v * f)
  case 3: return RGB(r: 0, g: v * (1 - f), b: v)
  case 4: return RGB(r: v * f, g: 0, b: v)
  default: return RGB(r: v, g: 0, b: v * (1 - f))
  }
}
func * (c: RGB, k: Double) -> RGB { RGB(r: c.r * k, g: c.g * k, b: c.b * k) }

/// 숨쉬듯 밝아졌다 어두워진다.
func breath(_ t: Double, _ period: Double) -> Double { 0.5 - 0.5 * cos(2 * .pi * t / period) }

/// 한 장면: 시각마다 정해진 색(없으면 그대로 둠)과, 정해진 때에 한 번 보내는 명령.
struct Scene {
  var length: Double
  var color: (Double) -> RGB?
  var cues: [(Double, String)] = []
  var reacts = false
}

let purple = RGB(r: 0.72, g: 0.1, b: 1)

func light() -> Scene {
  Scene(length: 15, color: { t in
    if t < 6 { return purple * breath(t, 3) }
    if t < 13 { return hsv((t - 6) / 3.5, min(1, (t - 6) * 2)) }
    return hsv(0) * max(0, 1 - (t - 13) / 1.6)
  })
}

/// 폭탄 돌리기: 째깍이 점점 빨라지다가 펑.
func bomb() -> Scene {
  var cues: [(Double, String)] = [], ticks: [Double] = [], t = 0.3, gap = 0.9
  while t < 8 {
    ticks.append(t)
    cues.append((t, "BEEP,2200,45"))
    cues.append((t, "VIB,40"))
    t += gap
    gap = max(0.13, gap * 0.88)
  }
  cues.append((8.2, "PAT,BOOM"))
  cues.append((8.2, "BEEP,500,600"))
  return Scene(length: 11, color: { t in
    if t >= 8.15 { return nil }  // 터지는 빛은 공에 들어 있는 패턴
    guard let last = ticks.last(where: { $0 <= t }) else { return RGB() }
    let heat = min(1, t / 8)
    return RGB(r: 1, g: 0.55 * (1 - heat), b: 0) * max(0.15, 1 - (t - last) / 0.35)
  }, cues: cues)
}

func win() -> Scene {
  let notes: [(Double, Int, Int)] = [(0, 1047, 110), (0.14, 1319, 110), (0.28, 1568, 110),
                                     (0.42, 2093, 220), (0.7, 1568, 110), (0.84, 2093, 480)]
  return Scene(length: 4.5, color: { t in
    t < 1.4 ? hsv(0.33 + t * 0.9) : hsv(0.33) * max(0, 1 - (t - 2.4) / 1.8)
  }, cues: notes.map { ($0.0, "BEEP,\($0.1),\($0.2)") } + [(0, "VIB,120"), (0.84, "VIB,300")])
}

/// 손으로 흔들거나 돌리면 공이 바로 반응한다.
func react() -> Scene {
  Scene(length: 40, color: { _ in nil }, cues: [(0, "MODE,GAME")], reacts: true)
}

func join(_ parts: [Scene]) -> Scene {
  var starts: [Double] = [], cues: [(Double, String)] = [], at = 0.0
  for p in parts {
    starts.append(at)
    cues += p.cues.map { ($0.0 + at, $0.1) }
    at += p.length
  }
  return Scene(length: at, color: { t in
    let i = starts.lastIndex(where: { $0 <= t }) ?? 0
    return parts[i].color(t - starts[i])
  }, cues: cues)
}

/// 촬영 시작 신호: 흰빛과 삐 소리 세 번, 그리고 1초 어둠 (편집할 때 잘라 내는 자리).
func countdown() -> Scene {
  Scene(length: 4, color: { t in
    t < 3 && t - floor(t) < 0.25 ? RGB(r: 0.8, g: 0.8, b: 0.8) : RGB()
  }, cues: [(0, "BEEP,1760,110"), (1, "BEEP,1760,110"), (2, "BEEP,1760,110")])
}

let scenes: [String: () -> Scene] = [
  "light": { join([countdown(), light()]) },
  "bomb": { join([countdown(), bomb()]) },
  "win": { join([countdown(), win()]) },
  "react": { join2(countdown(), react()) },
  "all": { join([countdown(), light(), bomb(), win()]) },
  "check": { Scene(length: 2, color: { t in purple * breath(t, 2) }, cues: [(0.9, "VIB,80")]) },
]

/// 반응 장면은 신호 뒤부터 흔들기를 받는다.
func join2(_ a: Scene, _ b: Scene) -> Scene {
  var s = join([a, b])
  s.reacts = b.reacts
  return s
}

final class Show: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  var central: CBCentralManager!
  var ball: CBPeripheral?
  var command: CBCharacteristic?, audio: CBCharacteristic?
  /// 공 없이 시험하기: 보낼 것을 기록만 한다.
  let dry = ballName == "none"
  /// 공이 알려 준 배터리 (%, 충전 중).
  var battery: (Int, Bool)?
  let talk = Talk()
  private var orders: [Data] = []  // 보낼 명령 (소리보다 먼저)
  private var sound: [Data] = [], soundAt = 0, soundFrom = Date(), packetSeconds = 0.0
  var nextId = 1, acks = 0, sent = 0
  var scene: Scene?, sceneName = "", startedAt = Date(), cueAt = 0
  var shown: (Int, Int, Int)?
  var hue = 0.0, flashAt = Date.distantPast, spinUntil = Date.distantPast
  let control = URL(fileURLWithPath: dir).appendingPathComponent("control")
  let logFile = URL(fileURLWithPath: dir).appendingPathComponent("log.txt")

  func log(_ s: String) {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    let line = Data("\(f.string(from: Date())) \(s)\n".utf8)
    if let h = try? FileHandle(forWritingTo: logFile) {
      h.seekToEndOfFile()
      h.write(line)
      h.closeFile()
    } else {
      try? line.write(to: logFile)
    }
  }

  func start() {
    log("START \(ballName)")
    if !dry { central = CBCentralManager(delegate: self, queue: .main) }
    Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
  }

  func send(_ body: String) {
    if dry { return body.hasPrefix("LED") ? () : log("DRY \(body)") }
    guard ball?.state == .connected, command != nil else { return }
    orders.append(Data("C,\(nextId),\(body)".utf8))
    nextId = nextId % 99 + 1
    sent += 1
    pump()
  }

  /// 공이 받을 수 있는 만큼만 보낸다. 소리는 2.5초만 앞서 보낸다 (공 안 자리는 약 5초).
  func pump() {
    guard let ball, ball.state == .connected, let command else { return }
    while ball.canSendWriteWithoutResponse {
      if !orders.isEmpty {
        ball.writeValue(orders.removeFirst(), for: command, type: .withoutResponse)
      } else if let audio, soundAt < sound.count,
                Double(soundAt) * packetSeconds - Date().timeIntervalSince(soundFrom) < 2.5 {
        ball.writeValue(sound[soundAt], for: audio, type: .withoutResponse)
        soundAt += 1
      } else {
        return
      }
    }
  }

  func play(_ pcm: [Int16]) {
    let max = min(182, ball?.maximumWriteValueLength(for: .withoutResponse) ?? 182)
    sound = [Data([0])] + voicePackets(pcm, maxBytes: max) + [Data([2])]
    soundAt = 0
    soundFrom = Date()
    packetSeconds = Double((max - 5) * 2) / voiceRate
    if dry { return log("DRY 소리 묶음 \(sound.count)개") }
    if audio == nil { log("NO_SPEAKER") }
    pump()
  }

  /// 공의 소리를 바로 멈춘다.
  func hush() {
    guard soundAt > 0 else { return }
    sound = [Data([0]), Data([2])]
    soundAt = 0
    soundFrom = Date()
    pump()
  }

  func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) { pump() }

  func show(_ c: RGB) {
    func level(_ x: Double) -> Int { Int((pow(min(1, max(0, x)), 2.2) * 255).rounded()) }
    let v = (level(c.r), level(c.g), level(c.b))
    if let s = shown, s == v { return }
    shown = v
    send("LED,\(v.0),\(v.1),\(v.2)")
  }

  func stop() {
    scene = nil
    shown = nil
    show(RGB())
    send("VIB,0")
  }

  func tick() {
    pump()
    talk.tick()
    if let text = try? String(contentsOf: control, encoding: .utf8) {
      try? FileManager.default.removeItem(at: control)
      let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if name == "quit" {
        talk.close()
        stop()
        log("QUIT")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
      } else if name == "stop" {
        talk.close()
        stop()
        log("STOPPED")
      } else if command == nil, !dry {
        log("NOT_CONNECTED \(name)")
      } else if talking(name) {
        scene = nil
      } else if let make = scenes[name] {
        talk.close()
        scene = make()
        sceneName = name
        startedAt = Date()
        cueAt = 0
        shown = nil
        acks = 0
        sent = 0
        scene!.cues.sort { $0.0 < $1.0 }
        log("SCENE \(name) \(scene!.length)s")
      } else {
        log("UNKNOWN \(name)")
      }
    }
    guard let s = scene else { return }
    let t = Date().timeIntervalSince(startedAt)
    if t >= s.length {
      stop()
      log("DONE \(sceneName) sent=\(sent) acks=\(acks)")
      return
    }
    while cueAt < s.cues.count, s.cues[cueAt].0 <= t {
      send(s.cues[cueAt].1)
      cueAt += 1
    }
    if let c = s.color(t) {
      show(c)
    } else if s.reacts {
      let now = Date(), flash = now.timeIntervalSince(flashAt)
      if now < spinUntil {
        show(hsv(t * 1.2))
      } else if flash < 0.9 {
        show(hsv(hue) * (1 - flash / 0.9))
      } else {
        show(RGB(r: 0.1, g: 0.25, b: 0.9) * (0.35 + 0.3 * breath(t, 3)))
      }
    }
  }

  /// 이야기 촬영 명령이면 실행한다.
  func talking(_ name: String) -> Bool {
    let part = name.split(separator: ":", maxSplits: 1).map(String.init)
    switch part[0] {
    case "talk": talk.open()
    case "greet": talk.greet()
    case "event" where part.count > 1: event(part[1])  // 공이 보낸 것처럼 넣기 (시험용)
    case "ear-test": talk.earTest()
    case "speaker-test": talk.speakerTest()
    case "loud-test": talk.loudTest()
    case "voice-mac": talk.onMac = true
    case "voice-ball": talk.onMac = false
    case "say" where part.count > 1: talk.ask(part[1])  // 아이 말을 글로 대신 넣기
    case "hear" where part.count > 1: talk.listen(file: URL(fileURLWithPath: part[1]))
    default: return false
    }
    log("OK \(name)")
    return true
  }

  func event(_ line: String) {
    let f = line.split(separator: ",").map(String.init)
    if f.first == "A" {
      acks += 1
      if f.last == "ERR" { log(line) }
      return
    }
    log(line)
    if f.first == "S", f.count > 4, let b = Int(f[3]), b >= 0 { battery = (b, f[4] == "1") }
    if f.first == "E", f.count > 2 {
      if f[2] == "SHK" { talk.shaken() }
      if f[2] == "IMP" { talk.bumped() }
    }
    guard f.first == "E", f.count > 2, let s = scene, s.reacts,
          Date().timeIntervalSince(startedAt) > 4 else { return }
    if f[2] == "SHK" {
      hue += 0.17
      flashAt = Date()
      send("VIB,90")
      send("BEEP,\(1047 + Int((hue - floor(hue)) * 1500)),90")
    } else if f[2] == "SPN" {
      spinUntil = Date().addingTimeInterval(2.5)
      send("PAT,OK")
      shown = nil
    }
  }

  // ---- 블루투스 ----

  func centralManagerDidUpdateState(_ c: CBCentralManager) {
    log("BLUETOOTH state=\(c.state.rawValue) permission=\(CBCentralManager.authorization.rawValue)")
    if c.state == .poweredOn { look() }
  }

  func look() {
    log("SCANNING")
    central.scanForPeripherals(withServices: [service])
  }

  func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                      advertisementData: [String: Any], rssi: NSNumber) {
    let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? p.name ?? "?"
    guard name == ballName, ball == nil else { return }
    log("FOUND \(name) rssi=\(rssi)")
    ball = p
    p.delegate = self
    c.stopScan()
    c.connect(p)
  }

  func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
    p.discoverServices([service])
  }

  func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
    lost("FAILED \(error?.localizedDescription ?? "")")
  }

  func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
    lost("DISCONNECTED \(error?.localizedDescription ?? "")")
  }

  func lost(_ why: String) {
    log(why)
    ball = nil
    command = nil
    audio = nil
    orders = []
    sound = []
    scene = nil
    look()
  }

  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    for s in p.services ?? [] { p.discoverCharacteristics([eventId, commandId, audioId], for: s) }
  }

  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
    for ch in s.characteristics ?? [] {
      if ch.uuid == eventId { p.setNotifyValue(true, for: ch) }
      if ch.uuid == commandId { command = ch }
      if ch.uuid == audioId { audio = ch }
    }
    if command != nil { log("READY 소리=\(audio != nil) 한 번에=\(p.maximumWriteValueLength(for: .withoutResponse))") }
  }

  func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
    if let d = ch.value, let s = String(data: d, encoding: .utf8) { event(s) }
  }
}

let show = Show()
show.start()
RunLoop.main.run()
