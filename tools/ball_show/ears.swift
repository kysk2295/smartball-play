// 맥 마이크로 듣고 한국어 글자로 바꾼다. 맥 안에서만 바꾸므로 목소리는 인터넷으로 나가지 않는다.
import AVFoundation
import CoreAudio
import Speech

/// 마이크 소리를 그대로 넘겨 준다.
final class Mic {
  private let engine = AVAudioEngine()
  /// 마이크 소리가 올 때마다 (소리 스레드에서 부른다).
  var onSound: ((AVAudioPCMBuffer) -> Void)?
  private(set) var name = "기본 마이크"
  private var wanted = false

  init() {
    // 소리 장치가 바뀌면 맥이 듣기를 멈춘다. 쓰는 중이었으면 다시 켠다.
    NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                           queue: .main) { [weak self] _ in
      guard let self, self.wanted else { return }
      do { try self.start() } catch { show.log("MIC_ERROR \(error.localizedDescription)") }
      show.log("MIC_RESTART \(self.engine.isRunning)")
    }
  }

  func start() throws {
    wanted = true
    if engine.isRunning { return }
    let input = engine.inputNode
    input.removeTap(onBus: 0)
    // 아이폰이 가까이 있으면 그쪽 마이크가 잡힐 수 있어, 맥에 든 마이크로 정해 둔다.
    if let (id, label) = Mic.builtIn(), let unit = input.audioUnit {
      var now = AudioDeviceID(0), dev = id, size = UInt32(MemoryLayout<AudioDeviceID>.size)
      AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &now, &size)
      if now != id {
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &dev, size)
      }
      name = label
    }
    input.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] buffer, _ in self?.onSound?(buffer) }
    engine.prepare()
    try engine.start()
  }

  func stop() {
    wanted = false
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
  }

  private static func builtIn() -> (AudioDeviceID, String)? {
    func read<T: BitwiseCopyable>(_ id: AudioObjectID, _ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope,
                 _ empty: T) -> [T] {
      var at = AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
      var size: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(id, &at, 0, nil, &size) == noErr, size > 0 else { return [] }
      var out = [T](repeating: empty, count: Int(size) / MemoryLayout<T>.stride)
      return AudioObjectGetPropertyData(id, &at, 0, nil, &size, &out) == noErr ? out : []
    }
    let global = kAudioObjectPropertyScopeGlobal
    for id in read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, global, AudioDeviceID(0)) {
      let kind = read(id, kAudioDevicePropertyTransportType, global, UInt32(0)).first
      let inputs = read(id, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput, AudioStreamID(0))
      if kind == kAudioDeviceTransportTypeBuiltIn, !inputs.isEmpty { return (id, "맥 마이크") }
    }
    return nil
  }
}

/// 듣는 동안의 상태 (메인 스레드에서만 바꾼다).
private final class Hearing: @unchecked Sendable { var words = "", ended = false }

/// 한 번 듣기. 앱의 ears.dart와 같은 규칙: 7초 안에 말을 꺼내고, 1.5초 조용하면 끝.
final class Ears: @unchecked Sendable {
  static let toStart = 7.0, toEnd = 1.5, longest = 40.0
  let mic = Mic()
  private var job = 0
  private var close: (() -> Void)?

  /// 마이크에서 들은 크기 (dB, 기록용).
  private(set) var loudest: Float = -120
  /// 0.5초마다의 크기 (소리 시험용).
  private(set) var levels: [Int] = []
  private var half: (Date, Float) = (Date(), -120)

  /// [file]을 주면 마이크 대신 그 소리를 듣는다 (시험용).
  func hear(file: URL? = nil, toStart: Double = Ears.toStart, toEnd: Double = Ears.toEnd,
            onWords: @escaping (String) -> Void, done: @escaping (String) -> Void) {
    cancel()
    job += 1
    let mine = job
    loudest = -120
    levels = []
    half = (Date(), -120)
    let (sound, feed) = AsyncStream<AnalyzerInput>.makeStream()
    let it = Hearing()
    var quiet: Timer?, finish: () -> Void = {}
    let wait = { (s: Double) in
      quiet?.invalidate()
      quiet = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { _ in finish() }
    }
    let end = { [weak self] in  // 글자까지 다 나왔거나 기다릴 만큼 기다림
      guard !it.ended else { return }
      it.ended = true
      quiet?.invalidate()
      guard self?.job == mine else { return }
      self?.close = nil
      done(it.words.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    finish = { [weak self] in
      guard self?.job == mine else { return }
      self?.mic.onSound = nil
      feed.finish()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { end() }
    }
    close = { [weak self] in
      it.ended = true
      quiet?.invalidate()
      self?.mic.onSound = nil
      feed.finish()
    }
    wait(toStart)
    DispatchQueue.main.asyncAfter(deadline: .now() + Ears.longest) { if !it.ended { finish() } }

    Task {
      let t = SpeechTranscriber(locale: Locale(identifier: "ko-KR"), transcriptionOptions: [],
                                reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
      guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { return }
      let reading = Task {
        var fixed = ""
        for try await r in t.results {
          let now = fixed + String(r.text.characters)
          if r.isFinal { fixed = now }
          await MainActor.run {
            guard !it.ended, now != it.words, !now.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            it.words = now
            onWords(now)
            wait(toEnd)
          }
        }
        await MainActor.run { end() }
      }
      let analyzer = SpeechAnalyzer(modules: [t])
      do {
        try await analyzer.start(inputSequence: sound)
        let to = Resampler(format)
        let onSound: @Sendable (AVAudioPCMBuffer) -> Void = { b in
          let level = Ears.level(b)
          DispatchQueue.main.async { if self.job == mine { self.note(level) } }
          if let c = to.convert(b) { feed.yield(AnalyzerInput(buffer: c)) }
        }
        if let file {
          Task { try? await Ears.play(file, to, feed) { it.ended } }
        } else {
          try await MainActor.run {
            guard self.job == mine, !it.ended else { return }
            try self.mic.start()
            self.mic.onSound = onSound
          }
        }
        try await analyzer.finalizeAndFinishThroughEndOfInput()  // feed가 닫힐 때까지 기다린다
        try? await reading.value
      } catch {
        await MainActor.run {
          show.log("EARS_ERROR \(error.localizedDescription)")
          end()
        }
      }
      reading.cancel()
    }
  }

  func cancel() {
    job += 1
    close?()
    close = nil
  }

  private func note(_ level: Float) {
    loudest = max(loudest, level)
    half.1 = max(half.1, level)
    if Date().timeIntervalSince(half.0) >= 0.5 {
      levels.append(Int(half.1))
      half = (Date(), -120)
    }
  }

  private static func level(_ b: AVAudioPCMBuffer) -> Float {
    guard let s = b.floatChannelData?[0], b.frameLength > 0 else { return -120 }
    var sum: Float = 0
    for i in 0..<Int(b.frameLength) { sum += s[i] * s[i] }
    return 10 * log10(max(sum / Float(b.frameLength), 1e-12))
  }

  /// 소리 파일을 마이크처럼 제 빠르기로 넣고, 끝나면 조용한 소리를 이어 넣는다.
  private static func play(_ url: URL, _ to: Resampler, _ feed: AsyncStream<AnalyzerInput>.Continuation,
                           until stopped: @escaping () -> Bool) async throws {
    let f = try AVAudioFile(forReading: url)
    while !stopped(), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 2048) {
      if f.framePosition < f.length { try f.read(into: b) }
      if b.frameLength == 0 {
        b.frameLength = b.frameCapacity
        for c in 0..<Int(b.format.channelCount) { memset(b.floatChannelData![c], 0, Int(b.frameLength) * 4) }
      }
      if let c = to.convert(b) { feed.yield(AnalyzerInput(buffer: c)) }
      try await Task.sleep(nanoseconds: UInt64(Double(b.frameLength) / b.format.sampleRate * 1e9))
    }
  }
}

/// 마이크 소리를 말 알아듣기에 맞는 모양으로 바꾼다.
final class Resampler: @unchecked Sendable {
  private let to: AVAudioFormat
  private var converter: AVAudioConverter?
  init(_ to: AVAudioFormat) { self.to = to }

  func convert(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    if converter?.inputFormat != b.format {
      converter = AVAudioConverter(from: b.format, to: to)
      converter?.primeMethod = .none
    }
    let room = AVAudioFrameCount(Double(b.frameLength) * to.sampleRate / b.format.sampleRate) + 64
    guard let converter, let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return nil }
    var given = false, error: NSError?
    converter.convert(to: out, error: &error) { _, status in
      status.pointee = given ? .noDataNow : .haveData
      given = true
      return b
    }
    return error == nil && out.frameLength > 0 ? out : nil
  }
}
