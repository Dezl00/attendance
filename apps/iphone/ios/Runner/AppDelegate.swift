import AVFoundation
import Flutter
import LocalAuthentication
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, FlutterStreamHandler, AVAudioPlayerDelegate {
  private let audioEngine = AVAudioEngine()
  private var audioFile: AVAudioFile?
  private var recordingURL: URL?
  private var recordingStartedAt: Date?
  private var muted = false
  private let writeQueue = DispatchQueue(label: "beyond.bot.audio.write")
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
        self.startRecording(result: result)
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

  private func startRecording(result: @escaping FlutterResult) {
    AVAudioSession.sharedInstance().requestRecordPermission { [weak self] micGranted in
      guard let self else { return }
      guard micGranted else {
        DispatchQueue.main.async { result(false) }
        return
      }
      DispatchQueue.main.async {
        // Raw microphone capture only: all understanding and voice output
        // happen on the server with Gemini.
        do {
          try self.beginRecording()
          result(true)
        } catch {
          result(FlutterError(code: "beyond_bot_microphone", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func beginRecording() throws {
    _ = stopRecording()
    // Playback switches the session to .playback; leaving a player or that
    // category behind makes the input node report a zero format below.
    finishPlayback(completed: false)
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
      try session.setActive(true, options: .notifyOthersOnDeactivation)

      // Root cause of "No microphone input format": the shared engine was
      // stopped (and the session category had just changed, e.g. after
      // playing a reply), so inputNode still carried a stale zero format.
      // Reset and prepare the graph after activating the session, then
      // read the format; retry once with a fresh session activation if
      // the hardware format has not settled yet.
      var resolvedFormat: AVAudioFormat?
      for attempt in 0..<3 {
        if attempt > 0 {
          try? session.setActive(false, options: .notifyOthersOnDeactivation)
          try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
          try session.setActive(true, options: .notifyOthersOnDeactivation)
        }
        audioEngine.reset()
        audioEngine.prepare()
        let input = audioEngine.inputNode
        var candidate = input.outputFormat(forBus: 0)
        if candidate.sampleRate <= 0 || candidate.channelCount == 0 {
          candidate = input.inputFormat(forBus: 0)
        }
        if candidate.sampleRate > 0, candidate.channelCount > 0 {
          resolvedFormat = candidate
          break
        }
      }
      guard let inputFormat = resolvedFormat else {
        throw NSError(domain: "BeyondBot", code: 2, userInfo: [NSLocalizedDescriptionKey: "No microphone input format"])
      }
      let input = audioEngine.inputNode

      let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      let url = documents.appendingPathComponent("beyond-bot-voice.wav")
      try? FileManager.default.removeItem(at: url)
      recordingURL = url

      guard let outputFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true
      ) else { throw NSError(domain: "BeyondBot", code: 1) }
      // The two-argument AVAudioFile initializer defaults the processing
      // format to non-interleaved Float32; writing the converter's Int16
      // interleaved buffers into it traps inside CoreAudio (not a Swift
      // error, so try? cannot catch it) on the first tap buffer. Pin the
      // processing format to the exact format the converter produces.
      let file = try AVAudioFile(
        forWriting: url, settings: outputFormat.settings,
        commonFormat: .pcmFormatInt16, interleaved: true
      )
      guard file.processingFormat.sampleRate == outputFormat.sampleRate,
            file.processingFormat.channelCount == outputFormat.channelCount,
            file.processingFormat.commonFormat == outputFormat.commonFormat,
            file.processingFormat.isInterleaved == outputFormat.isInterleaved else {
        throw NSError(domain: "BeyondBot", code: 3, userInfo: [NSLocalizedDescriptionKey: "Audio file format mismatch"])
      }
      audioFile = file

      var converter = AVAudioConverter(from: inputFormat, to: outputFormat)
      guard converter != nil else {
        throw NSError(domain: "BeyondBot", code: 4, userInfo: [NSLocalizedDescriptionKey: "Audio converter unavailable"])
      }

      muted = false
      recordingStartedAt = Date()
      // format: nil lets the tap deliver buffers in the hardware format;
      // passing a format that differs from the hardware raises an ObjC
      // exception. The converter is rebuilt if a buffer ever arrives in a
      // different format than it was created for.
      input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
        guard let self, !self.muted else { return }
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0, buffer.format.channelCount > 0 else { return }
        if let channel = buffer.floatChannelData?[0] {
          var sum: Float = 0
          for index in 0..<Int(buffer.frameLength) { sum += channel[index] * channel[index] }
          let rms = sqrt(sum / Float(buffer.frameLength))
          let level = min(1, max(0, Double(rms) * 8))
          DispatchQueue.main.async { self.eventSink?(["level": level]) }
        }
        if converter == nil
            || converter!.inputFormat.sampleRate != buffer.format.sampleRate
            || converter!.inputFormat.channelCount != buffer.format.channelCount
            || converter!.inputFormat.commonFormat != buffer.format.commonFormat
            || converter!.inputFormat.isInterleaved != buffer.format.isInterleaved {
          converter = AVAudioConverter(from: buffer.format, to: outputFormat)
        }
        guard let activeConverter = converter else { return }
        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 1024)
        guard capacity > 0,
              let converted = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }
        var supplied = false
        var conversionError: NSError?
        activeConverter.convert(to: converted, error: &conversionError) { _, status in
          if supplied {
            status.pointee = .noDataNow
            return nil
          }
          supplied = true
          status.pointee = .haveData
          return buffer
        }
        if conversionError != nil {
          converter = nil
          return
        }
        if converted.frameLength > 0 {
          self.writeQueue.sync { try? file.write(from: converted) }
        }
      }
      audioEngine.prepare()
      try audioEngine.start()
    } catch {
      // Never leave a tap or a running engine behind after a failed start:
      // a leftover tap makes the next installTap raise an ObjC exception.
      _ = stopRecording()
      throw error
    }
  }

  private func stopRecording() -> [String: Any]? {
    audioEngine.inputNode.removeTap(onBus: 0)
    if audioEngine.isRunning { audioEngine.stop() }
    writeQueue.sync {}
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
