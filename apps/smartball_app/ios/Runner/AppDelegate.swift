import AVFoundation
import Flutter
import UIKit

// Apps built with the iOS 27 SDK must use the UIScene life cycle, or iOS stops them at launch.
// Flutter 3.22 has no scene delegate of its own, so the engine is started here and the window is
// made in SceneDelegate. After moving to a Flutter version with FlutterSceneDelegate, use that instead.
@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  let flutterEngine = FlutterEngine(name: "main")
  private let voice = VoiceMaker()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    flutterEngine.run()
    GeneratedPluginRegistrant.register(with: flutterEngine)
    FlutterMethodChannel(name: "smartball/voice", binaryMessenger: flutterEngine.binaryMessenger)
      .setMethodCallHandler { [voice] call, result in
        if call.method == "voice" { return result(voice.voiceLabel) }
        if call.method == "awake" {
          // Talking needs no touch, so iOS would lock the screen and cut the conversation.
          UIApplication.shared.isIdleTimerDisabled = (call.arguments as? Bool) ?? false
          return result(nil)
        }
        guard call.method == "synth", let text = call.arguments as? String else {
          return result(FlutterMethodNotImplemented)
        }
        voice.make(text) { result($0.map { FlutterStandardTypedData(bytes: $0) }) }
      }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene,
      let app = UIApplication.shared.delegate as? AppDelegate
    else { return }
    let window = UIWindow(windowScene: windowScene)
    window.rootViewController =
      app.flutterEngine.viewController
      ?? FlutterViewController(engine: app.flutterEngine, nibName: nil, bundle: nil)
    self.window = window
    app.window = window  // plugins look the window up here
    window.makeKeyAndVisible()
  }
}

/// Turns text into 16 kHz mono 16-bit sound without playing it, for the ball's speaker.
/// The best Korean voice installed on the phone is used (premium, then enhanced, then default).
final class VoiceMaker {
  private var jobs: [ObjectIdentifier: AVSpeechSynthesizer] = [:]

  /// Name and quality of the voice in use, for the settings screen.
  var voiceLabel: String? {
    bestVoice.map { v in
      let quality = v.quality.rawValue
      return "\(v.name) · \(quality >= 3 ? "최고 품질" : quality == 2 ? "고품질" : "기본 품질")"
    }
  }

  private var bestVoice: AVSpeechSynthesisVoice? {
    // Eloquence voices (Eddy, Flo, ...) sound robotic and are hard to follow on a small speaker.
    AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language == "ko-KR" && !$0.identifier.contains("eloquence") }
      .max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "ko-KR")
  }

  func make(_ text: String, done: @escaping (Data?) -> Void) {
    let synth = AVSpeechSynthesizer()
    let id = ObjectIdentifier(synth)
    jobs[id] = synth  // must stay alive until the last buffer
    let say = AVSpeechUtterance(string: text)
    say.voice = bestVoice
    say.rate = 0.44  // a little slower than normal: easier to follow
    say.pitchMultiplier = 1.05
    var parts: [AVAudioPCMBuffer] = []
    var finished = false
    let finish = { [weak self] in
      DispatchQueue.main.async {
        guard !finished else { return }
        finished = true
        self?.jobs[id] = nil
        let sound = parts
        DispatchQueue.global(qos: .userInitiated).async {
          let data = VoiceMaker.convert(sound)
          DispatchQueue.main.async { done(data) }
        }
      }
    }
    synth.write(say) { buffer in
      guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return finish() }
      // Copy now: iOS may reuse the buffer after this callback.
      guard let copy = AVAudioPCMBuffer(pcmFormat: pcm.format, frameCapacity: pcm.frameLength)
      else { return }
      copy.frameLength = pcm.frameLength
      let from = UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList)
      let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
      for (a, b) in zip(from, to) {
        if let src = a.mData, let dst = b.mData { memcpy(dst, src, Int(a.mDataByteSize)) }
      }
      DispatchQueue.main.async { parts.append(copy) }
    }
    // A voice that never answers must not block the game.
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { finish() }
  }

  private static func convert(_ parts: [AVAudioPCMBuffer]) -> Data? {
    guard let from = parts.first?.format,
      let to = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true),
      let converter = AVAudioConverter(from: from, to: to)
    else { return nil }
    let frames = parts.reduce(0) { $0 + Int($1.frameLength) }
    let room = AVAudioFrameCount(Double(frames) * 16000 / from.sampleRate) + 4096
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
    guard error == nil, out.frameLength > 0, let samples = out.int16ChannelData else { return nil }
    return Data(bytes: samples[0], count: Int(out.frameLength) * 2)
  }
}
