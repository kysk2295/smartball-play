// 이야기 촬영: 폰이 카메라로 쓰이는 동안 맥이 앱 대신 듣고, 서버에 묻고, 공으로 대답한다.
// 순서와 빛은 앱의 talk_flow.dart와 같다. 공을 흔들면 시작하고, 조용하면 쉰다.
import AVFoundation
import Foundation

final class Talk {
  enum Phase { case off, ready, listening, thinking, speaking }
  let ears = Ears(), maker = VoiceMaker()
  private(set) var phase = Phase.off
  private var lines: [[String: String]] = []
  private var kept: String?
  private var rainbow: Timer?
  private var gen = 0, said = 0, readyAt = Date()
  private var mouth: AVAudioPlayer?
  /// 공 스피커가 잘 안 들리면 맥 스피커로 말한다.
  var onMac = false

  private let greetings = ["안녕! 나 불렀어? 무슨 이야기 할까?", "안녕! 오늘은 어떤 하루였어?", "나 여기 있어! 궁금한 거 있어?"]
  private let colors: [String: (Int, Int, Int)] = [
    "listen": (0, 90, 255), "think": (140, 60, 255), "red": (255, 25, 15), "orange": (255, 100, 0),
    "yellow": (255, 180, 20), "green": (20, 220, 80), "blue": (0, 90, 255), "purple": (140, 60, 255),
    "pink": (255, 60, 140), "white": (200, 200, 200),
  ]

  // ---- 조종 ----

  func open() {
    show.log("TALK 목소리=\(maker.label) 나오는 곳=\(onMac ? "맥" : "공")")
    if !show.dry {
      // 처음 한 번 맥이 마이크를 써도 되는지 묻는다.
      AVCaptureDevice.requestAccess(for: .audio) { ok in
        DispatchQueue.main.async {
          show.log("MIC_ALLOWED \(ok)")
          do { if ok { try self.ears.mic.start() } } catch { show.log("MIC_ERROR \(error.localizedDescription)") }
          show.log("MIC \(self.ears.mic.name)")
        }
      }
    }
    lines = []
    kept = nil
    getReady()
  }

  func close() {
    guard phase != .off else { return }
    gen += 1
    ears.cancel()
    ears.mic.stop()
    mouth?.stop()
    show.hush()
    shine("off")
    phase = .off
    show.log("TALK_OFF")
  }

  /// 흔들 때까지 기다린다 (은은한 노란빛).
  private func getReady() {
    gen += 1
    ears.cancel()
    rainbow?.invalidate()
    phase = .ready
    readyAt = Date()
    if let kept { shine(kept) }
    show.log("READY_TO_SHAKE")
  }

  func tick() {
    guard phase == .ready, kept == nil else { return }
    // 10분 넘게 아무도 안 흔들면 빛을 꺼서 배터리를 아낀다 (흔들면 그대로 시작한다).
    if Date().timeIntervalSince(readyAt) > 600 { return show.show(RGB()) }
    show.show(RGB(r: 1, g: 0.72, b: 0.25) * (0.12 + 0.18 * breath(Date().timeIntervalSince(readyAt), 3)))
  }

  private var bumpAt = Date.distantPast

  /// 살살 흔들면 공은 "흔들림"이 아니라 "부딪힘"을 0.5초마다 보낸다. 잇달아 두 번이면 흔든 것으로 본다.
  /// (한 번뿐이면 내려놓은 것일 수 있다.)
  func bumped() {
    let last = bumpAt
    bumpAt = Date()
    if bumpAt.timeIntervalSince(last) < 1.2, last > readyAt { shaken() }
  }

  func shaken() {
    guard phase == .ready, Date().timeIntervalSince(readyAt) > 1.2 else { return }
    show.log("SHAKEN")
    lines.isEmpty ? greet() : listen()
  }

  func greet() {
    gen += 1
    lines = []
    kept = nil
    let mine = gen
    speak(greetings.randomElement()!, light: "yellow", buzz: true) { if mine == self.gen { self.listen() } }
  }

  // ---- 듣기 → 생각 → 말하기 ----

  func listen(file: URL? = nil) {
    gen += 1
    let mine = gen
    phase = .listening
    shine(kept ?? "listen")
    show.log("LISTEN")
    ears.hear(file: file, onWords: { show.log("  … \($0)") }) { words in
      guard mine == self.gen else { return }
      show.log("HEARD \"\(words)\" 크기=\(Int(self.ears.loudest))dB")
      // 잡음만 들리면 "." 같은 것이 나온다: 아무 말도 없었던 것으로 본다.
      words.rangeOfCharacter(from: .alphanumerics) == nil ? self.getReady() : self.ask(words)
    }
  }

  func ask(_ text: String) {
    gen += 1
    let mine = gen, t0 = Date()
    ears.cancel()
    lines.append(["who": "child", "text": String(text.prefix(300))])
    phase = .thinking
    shine(kept ?? "think")
    var body: [String: Any] = ["lines": Array(lines.suffix(16))]
    if let b = show.battery {
      body["battery"] = b.0
      body["charging"] = b.1
    }
    var req = URLRequest(url: URL(string: serverUrl + "/v1/chat")!, timeoutInterval: 25)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("ball-show-mac", forHTTPHeaderField: "X-Device-Id")
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)
    URLSession.shared.dataTask(with: req) { data, _, error in
      DispatchQueue.main.async {
        guard mine == self.gen else { return }
        let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let reply = j["reply"] as? String
        if reply == nil { show.log("SERVER_ERROR \(error?.localizedDescription ?? "\(j)")") }
        let light = j["light"] as? String ?? "blue", keep = j["keep_light"] as? Bool == true
        let action = reply == nil ? "end" : j["action"] as? String ?? "none"
        show.log(String(format: "ANSWER %.1f초 %@ 남은 횟수=%@", Date().timeIntervalSince(t0), action, "\(j["chat_left"] ?? "?")"))
        if keep { self.kept = light }
        self.speak(reply ?? "앗, 지금은 연결이 안 되나 봐. 조금 뒤에 다시 이야기하자!",
                   light: self.kept ?? light, buzz: j["buzz"] as? Bool == true) {
          guard mine == self.gen else { return }
          if action == "none" { return self.listen() }
          show.log("END \(action)")
          self.lines = []
          self.kept = nil
          self.shine("off")
          self.getReady()
        }
      }
    }.resume()
  }

  private func speak(_ text: String, light: String, buzz: Bool, then: @escaping () -> Void) {
    phase = .speaking
    lines.append(["who": "ball", "text": text])
    shine(light)
    if buzz { show.send("VIB,180") }
    say(text, then: then)
  }

  /// 소리를 만들어 틀고, 다 나오면 알려 준다.
  func say(_ text: String, then: @escaping () -> Void) {
    maker.make(text) { pcm in
      guard let pcm, pcm.contains(where: { abs(Int($0)) >= 100 }) else {
        show.log("VOICE_ERROR")
        return then()
      }
      let out = self.onMac ? pcm : forSmallSpeaker(pcm)
      self.said += 1
      let wav = URL(fileURLWithPath: dir).appendingPathComponent(String(format: "said-%02d.wav", self.said))
      saveWav(pcm, wav)
      let long = Double(pcm.count) / voiceRate
      show.log("SAY \(wav.lastPathComponent) \(String(format: "%.1f초", long)) \"\(text)\"")
      if self.onMac {
        self.mouth = try? AVAudioPlayer(contentsOf: wav)
        self.mouth?.play()
      } else {
        show.play(out)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + long + 0.5) { then() }
    }
  }

  /// 공이 말하는 것을 맥 마이크로 들어 보고, 알아들을 만한지 본다.
  func earTest() {
    let text = "공룡은 아주 먼 옛날에 커다란 별똥별이 떨어져서 사라졌대."
    show.log("EAR_TEST \"\(text)\"")
    ears.hear(toStart: 9, toEnd: 3, onWords: { _ in }) { words in
      show.log("EAR_TEST_HEARD \"\(words)\" 0.5초마다 크기=\(self.ears.levels)")
    }
    // 조용할 때 2초 → 삐 소리 → 말
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { show.send("BEEP,2200,500") }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.say(text) {} }
  }

  /// 전의 소리와 가장 큰 소리를 공에서 번갈아 들려준다.
  func loudTest() {
    gen += 1
    phase = .speaking
    shine("yellow")
    func one(_ text: String, _ loud: Bool, _ then: @escaping () -> Void) {
      maker.make(text) { pcm in
        guard let pcm else { return then() }
        show.log("LOUD_TEST \(loud ? "최대" : "전")")
        show.play(forSmallSpeaker(pcm, loud: loud))
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(pcm.count) / voiceRate + 0.8) { then() }
      }
    }
    one("하나. 안녕! 나 불렀어?", false) {
      one("둘. 안녕! 나 불렀어?", true) {
        one("하나. 안녕! 나 불렀어?", false) {
          one("둘. 안녕! 나 불렀어?", true) {
            show.log("LOUD_TEST 끝")
            self.getReady()
          }
        }
      }
    }
  }

  /// 스피커가 살아 있는지: 가장 큰 2500 Hz를 0.5초씩 네 번, 그다음 공이 스스로 내는 1500 Hz 삐 소리.
  /// 그 음만 골라 재므로 사람 귀에 겨우 들리는 소리도 잡힌다.
  func speakerTest() {
    final class Tape: @unchecked Sendable { var s: [Float] = [], rate = 48000.0 }
    let tape = Tape(), lock = NSLock()
    ears.cancel()
    ears.mic.onSound = { b in
      guard let d = b.floatChannelData?[0] else { return }
      lock.lock()
      tape.rate = b.format.sampleRate
      tape.s += UnsafeBufferPointer(start: d, count: Int(b.frameLength))
      lock.unlock()
    }
    let tone = (0..<64000).map { i in (i / 8000) % 2 == 0 ? Int16(30000 * sin(2 * .pi * 2500 * Double(i) / voiceRate)) : 0 }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
      if self.onMac {
        let f = URL(fileURLWithPath: dir).appendingPathComponent("tone.wav")
        saveWav(tone, f)
        self.mouth = try? AVAudioPlayer(contentsOf: f)
        self.mouth?.play()
      } else {
        show.play(tone)
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { show.send("BEEP,1500,1000") }
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
      self.ears.mic.onSound = nil
      lock.lock()
      let s = tape.s, n = Int(tape.rate / 4)
      lock.unlock()
      func power(_ at: Int, _ hz: Double) -> Double {
        let c = 2 * cos(2 * .pi * hz / tape.rate)
        var p = 0.0, q = 0.0
        for i in 0..<n {
          let w = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(n))
          (p, q) = (Double(s[at + i]) * w + c * p - q, p)
        }
        return p * p + q * q - c * p * q + 1e-12
      }
      for hz in [2500.0, 1500.0] {
        let over = stride(from: 0, to: s.count - n, by: n).map { at -> Int in
          let near = (power(at, hz - 90) + power(at, hz + 90) + power(at, hz - 150) + power(at, hz + 150)) / 4
          return Int(10 * log10(power(at, hz) / near))
        }
        show.log("TONE \(Int(hz))Hz 0.25초마다 주변보다 몇 dB 큰지=\(over)")
      }
      self.getReady()
    }
  }

  private func shine(_ name: String) {
    rainbow?.invalidate()
    let set = { (n: String) in
      let c = self.colors[n] ?? (0, 0, 0)
      show.shown = nil
      show.send("LED,\(c.0),\(c.1),\(c.2)")
    }
    show.log("LIGHT \(name)")
    guard name == "rainbow" else { return set(name) }
    let all = ["red", "orange", "yellow", "green", "blue", "purple"]
    var i = 0
    set(all[0])
    rainbow = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { _ in
      i += 1
      set(all[i % all.count])
    }
  }
}
