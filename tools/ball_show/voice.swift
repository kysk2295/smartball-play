// 공 목소리: 글 → 16 kHz 소리 → 작은 스피커에 맞게 다듬기 → 공으로 보낼 묶음.
// 앱과 같은 소리가 나야 하므로 앱의 AppDelegate.swift(VoiceMaker)와 ball_voice.dart를 그대로 옮겼다.
import AVFoundation
import Foundation

let voiceRate = 16000.0

/// 글을 소리로 만든다 (틀지는 않는다).
final class VoiceMaker {
  private var jobs: [ObjectIdentifier: AVSpeechSynthesizer] = [:]

  private var bestVoice: AVSpeechSynthesisVoice? {
    AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language == "ko-KR" && !$0.identifier.contains("eloquence") }
      .max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "ko-KR")
  }
  var label: String { bestVoice.map { "\($0.name) 품질 \($0.quality.rawValue)" } ?? "없음" }

  func make(_ text: String, done: @escaping ([Int16]?) -> Void) {
    let synth = AVSpeechSynthesizer(), id = ObjectIdentifier(synth)
    jobs[id] = synth
    let say = AVSpeechUtterance(string: text)
    say.voice = bestVoice
    say.rate = 0.44
    say.pitchMultiplier = 1.05
    var parts: [AVAudioPCMBuffer] = [], finished = false
    let finish = { [weak self] in
      DispatchQueue.main.async {
        guard !finished else { return }
        finished = true
        self?.jobs[id] = nil
        let sound = parts
        DispatchQueue.global(qos: .userInitiated).async {
          let pcm = VoiceMaker.to16k(sound)
          DispatchQueue.main.async { done(pcm) }
        }
      }
    }
    synth.write(say) { buffer in
      guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return finish() }
      guard let copy = AVAudioPCMBuffer(pcmFormat: pcm.format, frameCapacity: pcm.frameLength) else { return }
      copy.frameLength = pcm.frameLength
      let from = UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList)
      let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
      for (a, b) in zip(from, to) {
        if let src = a.mData, let dst = b.mData { memcpy(dst, src, Int(a.mDataByteSize)) }
      }
      DispatchQueue.main.async { parts.append(copy) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { finish() }
  }

  private static func to16k(_ parts: [AVAudioPCMBuffer]) -> [Int16]? {
    guard let from = parts.first?.format,
          let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: voiceRate, channels: 1, interleaved: true),
          let converter = AVAudioConverter(from: from, to: to) else { return nil }
    let frames = parts.reduce(0) { $0 + Int($1.frameLength) }
    let room = AVAudioFrameCount(Double(frames) * voiceRate / from.sampleRate) + 4096
    guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return nil }
    var next = 0
    var error: NSError?
    converter.convert(to: out, error: &error) { _, status in
      guard next < parts.count else {
        status.pointee = .endOfStream
        return nil
      }
      status.pointee = .haveData
      next += 1
      return parts[next - 1]
    }
    guard error == nil, out.frameLength > 0, let s = out.int16ChannelData else { return nil }
    return Array(UnsafeBufferPointer(start: s[0], count: Int(out.frameLength)))
  }
}

/// 16 mm 스피커로 들리게 다듬는다 (ball_voice.dart의 forSmallSpeaker).
/// [loud]: 스피커 한도(1 W) 바로 아래까지 키운다. 이 스피커가 못 내는 낮은 소리를 더 빼고 그 힘을 높은 소리에 쓴다.
/// 모의로 0.56 → 0.94 W, 귀에 들리는 크기 +6 dB, 말 알아듣기는 그대로. 소리는 조금 얇고 거칠어진다.
func forSmallSpeaker(_ pcm: [Int16], loud: Bool = true) -> [Int16] {
  let n = pcm.count
  var y = pcm.map { Double($0) / 32768 }
  func highPass(_ hz: Double, _ mix: (Double, Double) -> Double) {
    let k = exp(-2 * .pi * hz / voiceRate)
    var last = 0.0, h = 0.0
    for i in 0..<n {
      h = k * (h + y[i] - last)
      last = y[i]
      y[i] = mix(last, h)
    }
  }
  if loud { highPass(800) { _, h in h } }
  highPass(loud ? 800 : 500) { _, h in h }
  highPass(2000) { v, h in v + (loud ? 8 : 3) * h }
  let drive = loud ? 2.84 : 1.0
  let t = tan(.pi * 900 / voiceRate), a = (t - 1) / (t + 1)
  for _ in 0..<4 {
    var x1 = 0.0, y1 = 0.0
    for i in 0..<n {
      let v = y[i]
      y1 = a * v + x1 - a * y1
      x1 = v
      y[i] = y1
    }
  }
  let top = y.reduce(0) { max($0, abs($1)) }
  if top == 0 { return pcm }
  var power = 0.0
  for i in 0..<n {
    let v = y[i] / top
    power += 0.008 * (v * v - power)
    let size = power.squareRoot()
    y[i] = v * min(min(14, 1.2 / (size + 1e-6)), max(1, 14 * size / 0.02))
  }
  let look = 12
  var hold = [Double](repeating: 0, count: n + look), g = 1.0
  for i in 0..<(n + look) {
    var need = 1.0, k = max(0, i - look)
    while k <= i && k < n {
      need = min(need, 1 / max(abs(y[k]), 1e-9))
      k += 1
    }
    g = need < g ? need : g + (need - g) * 0.05
    hold[i] = g
  }
  var out = [Int16](repeating: 0, count: n), sum = hold[0..<look].reduce(0, +)
  for i in 0..<n {
    sum += hold[i + look]
    out[i] = Int16(min(32767, max(-32767, (drive * y[i] * sum / Double(look + 1) * 32767).rounded())))
    sum -= hold[i]
  }
  return out
}

/// IMA ADPCM 묶음 (펌웨어 SoundStream.h와 같은 모양).
private let steps = [
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97,
  107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796,
  876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428,
  4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350,
  22385, 24623, 27086, 29794, 32767,
]
private let moves = [-1, -1, -1, -1, 2, 4, 6, 8]

func voicePackets(_ pcm: [Int16], maxBytes: Int) -> [Data] {
  let per = (maxBytes - 5) * 2
  var pred = 0, index = 0, out: [Data] = []
  func encode(_ sample: Int) -> UInt8 {
    var diff = sample - pred, code = 0
    if diff < 0 {
      code = 8
      diff = -diff
    }
    let step = steps[index]
    var s = step, d = step >> 3
    for bit in [4, 2, 1] {
      if diff >= s {
        code |= bit
        diff -= s
        d += s
      }
      s >>= 1
    }
    pred = min(32767, max(-32768, code & 8 != 0 ? pred - d : pred + d))
    index = min(88, max(0, index + moves[code & 7]))
    return UInt8(code)
  }
  for at in stride(from: 0, to: pcm.count, by: per) {
    let n = min(per, pcm.count - at)
    var p = Data([1, UInt8(out.count & 0xFF), UInt8(pred & 0xFF), UInt8((pred >> 8) & 0xFF), UInt8(index)])
    p.append(Data(count: (n + 1) / 2))
    for i in 0..<n { p[5 + i / 2] |= encode(Int(pcm[at + i])) << (i % 2 == 1 ? 4 : 0) }
    out.append(p)
  }
  return out
}

/// 편집할 때 쓰려고 소리를 파일로 남긴다.
func saveWav(_ pcm: [Int16], _ url: URL) {
  func le(_ v: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8((v >> (8 * $0)) & 0xFF) }) }
  let bytes = pcm.count * 2
  var d = Data("RIFF".utf8) + le(36 + bytes, 4) + Data("WAVEfmt ".utf8) + le(16, 4) + le(1, 2) + le(1, 2)
  d += le(16000, 4) + le(32000, 4) + le(2, 2) + le(16, 2) + Data("data".utf8) + le(bytes, 4)
  pcm.withUnsafeBytes { d.append(contentsOf: $0) }
  try? d.write(to: url)
}
