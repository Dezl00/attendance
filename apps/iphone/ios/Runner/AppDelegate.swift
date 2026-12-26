import AVFoundation
import Flutter
import LocalAuthentication
import Speech
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, FlutterStreamHandler, AVAudioPlayerDelegate {
  private let audioEngine = AVAudioEngine()
  private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
  private var recognitionTask: SFSpeechRecognitionTask?
  private var audioFile: AVAudioFile?
  private var recordingURL: URL?
  private var recordingStartedAt: Date?
  private var muted = false
  private var player: AVAudioPlayer?
  private var playResult: FlutterResult?
  private var eventSink: FlutterEventSink?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(name: "beyond/device_security", binaryMessenger: messenger)
    let urlChannel = FlutterMethodChannel(name: "beyond/open_url", binaryMessenger: messenger)
    let botChannel = FlutterMethodChannel(name: "beyond/bot_audio", binaryMessenger: messenger)
    let botEvents = FlutterEventChannel(name: "beyond/bot_audio_events", binaryMessenger: messenger)
    botEvents.setStreamHandler(self)

    urlChannel.setMethodCallHandler { call, result in
      if call.method == "open",
         let args = call.arguments as? [String: Any],
         let raw = args["url"] as? String,
         let url = URL(string: raw) {
        UIApplication.shared.open(url)
      }
      result(nil)
    }
    channel.setMethodCallHandler { call, result in
      guard call.method == "available" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil))
    }
    botChannel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "startRecording":
        self.startRecording(locale: args["locale"] as? String ?? "ar-EG", result: result)
      case "stopRecording":
        result(self.stopRecording())
      case "cancelRecording":
        _ = self.stopRecording()
        if let url = self.recordingURL { try? FileManager.default.removeItem(at: url) }
        result(nil)
      case "setMuted":
        self.muted = args["muted"] as? Bool ?? false
        result(nil)
      case "playAudio":
        self.playAudio(base64: args["data"] as? String ?? "", result: result)
      case "stopAudio":
        self.finishPlayback(completed: false)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func startRecording(locale: String, result: @escaping FlutterResult) {
    AVAudioSession.sharedInstance().requestRecordPermission { [weak self] micGranted in
      guard let self else { return }
      guard micGranted else {
        DispatchQueue.main.async { result(false) }
        return
      }
      SFSpeechRecognizer.requestAuthorization { status in
        DispatchQueue.main.async {
          // Live captions are best-effort; recording still works if speech
          // recognition was declined, and Gemini transcribes the audio.
          do {
            try self.beginRecording(locale: locale, captions: status == .authorized)
            result(true)
          } catch {
            result(FlutterError(code: "beyond_bot_microphone", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  private func beginRecording(locale: String, captions: Bool) throws {
    _ = stopRecording()
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
    try session.setActive(true, options: .notifyOthersOnDeactivation)

    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let url = documents.appendingPathComponent("beyond-bot-voice.wav")
    try? FileManager.default.removeItem(at: url)
    recordingURL = url

    guard let outputFormat = AVAudioFormat(
      commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true
    ) else { throw NSError(domain: "BeyondBot", code: 1) }
    audioFile = try AVAudioFile(forWriting: url, settings: outputFormat.settings)

    let input = audioEngine.inputNode
    let inputFormat = input.outputFormat(forBus: 0)
    guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
      throw NSError(domain: "BeyondBot", code: 2)
    }

    if captions, let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)), recognizer.isAvailable {
      let request = SFSpeechAudioBufferRecognitionRequest()
      request.shouldReportPartialResults = true
      recognitionRequest = request
      recognitionTask = recognizer.recognitionTask(with: request) { [weak self] recognition, _ in
        if let text = recognition?.bestTranscription.formattedString {
          DispatchQueue.main.async { self?.eventSink?(["transcript": text]) }
        }
      }
    }

    muted = false
    recordingStartedAt = Date()
    input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
      guard let self, !self.muted else { return }
      self.recognitionRequest?.append(buffer)
      if let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 {
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += channel[index] * channel[index] }
        let rms = sqrt(sum / Float(buffer.frameLength))
        let level = min(1, max(0, Double(rms) * 8))
        DispatchQueue.main.async { self.eventSink?(["level": level]) }
      }
      let ratio = outputFormat.sampleRate / inputFormat.sampleRate
      let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 1024)
      guard let converted = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }
      var supplied = false
      var conversionError: NSError?
      converter.convert(to: converted, error: &conversionError) { _, status in
        if supplied {
          status.pointee = .noDataNow
          return nil
        }
        supplied = true
        status.pointee = .haveData
        return buffer
      }
      if conversionError == nil, converted.frameLength > 0 {
        try? self.audioFile?.write(from: converted)
      }
    }
    audioEngine.prepare()
    try audioEngine.start()
  }

  private func stopRecording() -> [String: Any]? {
    if audioEngine.isRunning {
      audioEngine.inputNode.removeTap(onBus: 0)
      audioEngine.stop()
    }
    recognitionRequest?.endAudio()
    recognitionTask?.cancel()
    recognitionRequest = nil
    recognitionTask = nil
    audioFile = nil
    let duration = recordingStartedAt.map { Date().timeIntervalSince($0) } ?? 0
    recordingStartedAt = nil
    guard let url = recordingURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
    return ["path": url.path, "duration": duration, "mime": "audio/wav"]
  }

  private func playAudio(base64: String, result: @escaping FlutterResult) {
    finishPlayback(completed: false)
    guard let data = Data(base64Encoded: base64) else {
      result(false)
      return
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [.duckOthers])
      try session.setActive(true, options: .notifyOthersOnDeactivation)
      player = try AVAudioPlayer(data: data)
      player?.delegate = self
      player?.prepareToPlay()
      playResult = result
      if player?.play() != true { finishPlayback(completed: false) }
    } catch {
      result(false)
    }
  }

  private func finishPlayback(completed: Bool) {
    player?.stop()
    player = nil
    let result = playResult
    playResult = nil
    result?(completed)
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    finishPlayback(completed: flag)
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    finishPlayback(completed: false)
  }
}
