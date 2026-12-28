import AVFoundation
import Flutter
import LocalAuthentication
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, FlutterStreamHandler, AVAudioPlayerDelegate {
  private var audioEngine: AVAudioEngine?
  private var startingRecording = false
  private var recordingGeneration = 0
  // Dart generation tokens (audit 3): a start whose token was
  // superseded by a stop/close while the permission prompt was up
  // must not start the mic, and a stale stop must not kill a newer
  // take/session.
  private var recordOwnerGeneration = 0
  private var recordWanted = false
  private var liveOwnerGeneration = 0
  private var liveWanted = false
  private var liveTurnStarted = false
  private var audioFile: AVAudioFile?
  private var recordingURL: URL?
  private var recordingStartedAt: Date?
  private var muted = false
  private let writeQueue = DispatchQueue(label: "beyond.bot.audio.write")
  private var player: AVAudioPlayer?
  private var playResult: FlutterResult?
  private var eventSink: FlutterEventSink?
  private var observersInstalled = false
  // Gemini Live prototype: one engine captures 16kHz PCM for streaming
  // and plays 24kHz PCM chunks as they arrive. .voiceChat mode gives
  // system echo cancellation so the model does not hear itself; this is
  // raw audio plumbing only, no device speech recognition or TTS.
  private var liveEngine: AVAudioEngine?
  private var livePlayer: AVAudioPlayerNode?
  private var liveGeneration = 0
  // Jitter buffer for Live playback: chunks used to be scheduled the
  // instant they arrived, so any network hiccup emptied the queue and
  // the reply stuttered into silence every few words. Hold the first
  // ~350ms, then play; if the queue ever drains mid-reply, re-buffer
  // ~350ms once instead of stuttering chunk by chunk.
  private var livePending = Data()
  private var livePlaying = false
  private var liveQueuedFrames = 0
  private var liveBufferTimer: DispatchWorkItem?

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
    let iconChannel = FlutterMethodChannel(name: "beyond/app_icon", binaryMessenger: messenger)
    iconChannel.setMethodCallHandler { call, result in
      guard call.method == "setRamadanIcon" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool ?? false
      let target: String? = enabled ? "RamadanIcon" : nil
      // Already on the requested icon: no system prompt again.
      guard UIApplication.shared.alternateIconName != target else {
        result(true)
        return
      }
      guard UIApplication.shared.supportsAlternateIcons else {
        result(FlutterError(code: "alternate_icon_unsupported", message: nil, details: nil))
        return
      }
      // iOS shows its one confirmation alert here; that is a system
      // requirement and cannot be skipped.
      UIApplication.shared.setAlternateIconName(target) { error in
        if let error {
          result(FlutterError(code: "alternate_icon_failed", message: error.localizedDescription, details: nil))
        } else {
          result(true)
        }
      }
    }
    let botChannel = FlutterMethodChannel(name: "beyond/bot_audio", binaryMessenger: messenger)
    let botEvents = FlutterEventChannel(name: "beyond/bot_audio_events", binaryMessenger: messenger)
    botEvents.setStreamHandler(self)
    installAudioObservers()

    urlChannel.setMethodCallHandler { call, result in
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      // Only https links to the known store hosts may leave the app;
      // anything else is refused loudly, not silently "opened".
      let allowedHosts: Set<String> = ["apps.apple.com", "itunes.apple.com", "play.google.com"]
      guard let args = call.arguments as? [String: Any],
            let raw = args["url"] as? String,
            let url = URL(string: raw),
            url.scheme == "https",
            let host = url.host?.lowercased(),
            allowedHosts.contains(host) else {
        result(FlutterError(code: "url_not_allowed", message: "URL not allowed", details: nil))
        return
      }
      UIApplication.shared.open(url) { opened in
        result(opened)
      }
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
      let generation = (args["generation"] as? NSNumber)?.intValue
      switch call.method {
      case "startRecording":
        self.startRecording(generation: generation, result: result)
      case "stopRecording":
        if let generation, generation < self.recordOwnerGeneration {
          result(nil)
        } else {
          result(self.stopRecording())
        }
      case "cancelRecording":
        if let generation, generation < self.recordOwnerGeneration {
          result(nil)
          return
        }
        if let generation { self.recordOwnerGeneration = generation }
        self.recordWanted = false
        let url = self.recordingURL
        _ = self.stopRecording()
        if let url { try? FileManager.default.removeItem(at: url) }
        result(nil)
      case "setMuted":
        self.muted = args["muted"] as? Bool ?? false
        result(nil)
      case "playAudio":
        self.playAudio(base64: args["data"] as? String ?? "", result: result)
      case "stopAudio":
        self.finishPlayback(completed: false)
        result(nil)
      case "liveStart":
        self.liveStart(generation: generation, result: result)
      case "liveStop":
        if let generation, generation < self.liveOwnerGeneration {
          result(nil)
          return
        }
        if let generation { self.liveOwnerGeneration = generation }
        self.liveWanted = false
        self.liveStop()
        result(nil)
      case "livePlay":
        self.livePlay(base64: args["data"] as? String ?? "")
        result(nil)
      case "liveFlush":
        self.liveFlush()
        result(nil)
      case "liveTurnEnd":
        self.liveFlushPending()
        self.liveTurnStarted = false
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

  // A phone call, Siri, a route change, or leaving the app must never leave
  // a dead engine that Dart still believes is recording, or a player whose
  // completion callback never arrives. Stop cleanly and tell Dart.
  private func installAudioObservers() {
    guard !observersInstalled else { return }
    observersInstalled = true
    let center = NotificationCenter.default
    center.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { [weak self] note in
      guard let self,
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
            AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
      self.handleAudioInterruption()
    }
    center.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
    ) { [weak self] note in
      guard let self,
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
            AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
      // Headphones unplugged: stop playback instead of blasting the speaker.
      self.finishPlayback(completed: false)
      self.liveFlush()
    }
    center.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.handleAudioInterruption()
    }
  }

  private func handleAudioInterruption() {
    // Call / Siri / background (audit 14): the Live engine holds the
    // microphone too, so it stops here as well — a dead Live engine
    // must never keep the mic or be reused afterwards.
    let wasRecording = audioEngine != nil
    let wasLive = liveEngine != nil || liveWanted
    recordWanted = false
    liveWanted = false
    if wasRecording {
      let url = recordingURL
      _ = stopRecording()
      if let url { try? FileManager.default.removeItem(at: url) }
    }
    if liveEngine != nil { liveStop() }
    finishPlayback(completed: false)
    if wasRecording || wasLive {
      eventSink?(["interrupted": true])
    }
  }

  private func startRecording(generation: Int?, result: @escaping FlutterResult) {
    if let generation {
      if generation < recordOwnerGeneration {
        result(FlutterError(code: "beyond_bot_mic_stale", message: "Stale recording generation", details: nil))
        return
      }
      recordOwnerGeneration = generation
    }
    recordWanted = true
    AVAudioSession.sharedInstance().requestRecordPermission { [weak self] micGranted in
      guard let self else { return }
      guard micGranted else {
        DispatchQueue.main.async {
          result(FlutterError(code: "beyond_bot_mic_denied", message: "Microphone permission denied", details: nil))
        }
        return
      }
      DispatchQueue.main.async {
        // Closed/cancelled while the permission prompt was up.
        if let generation,
           generation != self.recordOwnerGeneration || !self.recordWanted {
          result(false)
          return
        }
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
    // One start at a time: a second start while the first is settling
    // would install a second tap on bus 0, which raises an ObjC
    // exception that Swift cannot catch and crashes the app.
    // Already recording (double tap / restart race): keep the live take
    // instead of tearing it down and starting over.
    if let existing = audioEngine {
      if existing.isRunning { return }
      // Dead engine (interruption/route change): tear it down and
      // start fresh instead of reusing it.
      _ = stopRecording()
    }
    guard !startingRecording else {
      throw NSError(domain: "BeyondBot", code: 5, userInfo: [NSLocalizedDescriptionKey: "Recording is already starting"])
    }
    startingRecording = true
    defer { startingRecording = false }
    guard AVAudioSession.sharedInstance().isInputAvailable else {
      throw NSError(domain: "BeyondBot", code: 6, userInfo: [NSLocalizedDescriptionKey: "No microphone input is available"])
    }
    // Playback switches the session to .playback; leaving a player or that
    // category behind makes the input node report a zero format below.
    finishPlayback(completed: false)
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
      try session.setActive(true, options: .notifyOthersOnDeactivation)

      // Crash root cause in build 53: the shared engine was reset() and
      // then prepare() was called before inputNode was ever touched.
      // After reset the graph is empty, and prepare() on an empty graph
      // raises an ObjC exception (inputNode/outputNode == nullptr) that
      // try/catch cannot catch, so entering voice mode crashed. A fresh
      // engine per recording also avoids stale taps and stale hardware
      // formats from the previous session category. Order matters:
      // activate the session, touch inputNode, remove any tap, read the
      // format, install the tap, and only then prepare + start.
      let engine = AVAudioEngine()
      let input = engine.inputNode
      input.removeTap(onBus: 0)
      var inputFormat = input.outputFormat(forBus: 0)
      if inputFormat.sampleRate <= 0 || inputFormat.channelCount == 0 {
        inputFormat = input.inputFormat(forBus: 0)
      }
      guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
        throw NSError(domain: "BeyondBot", code: 2, userInfo: [NSLocalizedDescriptionKey: "No microphone input format"])
      }

      guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
        throw NSError(domain: "BeyondBot", code: 7, userInfo: [NSLocalizedDescriptionKey: "Documents directory unavailable"])
      }
      let url = documents.appendingPathComponent("beyond-bot-voice.wav")
      try? FileManager.default.removeItem(at: url)
      recordingURL = url

      guard let outputFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true
      ) else { throw NSError(domain: "BeyondBot", code: 1) }
      // Pin the file processing format to the exact format the converter
      // produces; the two-argument initializer defaults to Float32 and
      // writing Int16 buffers into it traps inside CoreAudio.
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
      recordingGeneration += 1
      let generation = recordingGeneration
      // format: nil lets the tap deliver buffers in the hardware format;
      // passing a format that differs from the hardware raises an ObjC
      // exception. The converter is rebuilt if a buffer ever arrives in a
      // different format than it was created for.
      input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
        guard let self, !self.muted, self.recordingGeneration == generation else { return }
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0, buffer.format.channelCount > 0 else { return }
        var rms: Float = 0
        if let channel = buffer.floatChannelData?[0] {
          var sum: Float = 0
          for index in 0..<Int(buffer.frameLength) { sum += channel[index] * channel[index] }
          rms = sqrt(sum / Float(buffer.frameLength))
        } else if let channel = buffer.int16ChannelData?[0] {
          var sum: Float = 0
          for index in 0..<Int(buffer.frameLength) {
            let sample = Float(channel[index]) / 32768
            sum += sample * sample
          }
          rms = sqrt(sum / Float(buffer.frameLength))
        }
        // Decibel scale, not linear RMS x 8: normal speech RMS sits near
        // 0.02-0.05, which linear scaling mapped to 0.16-0.40, so waves
        // barely moved and the silence bar was hard to cross. -50dB..0dB
        // maps speech to roughly 0.3-0.6 and silence to 0.
        let db = rms > 0 ? 20 * log10(Double(rms)) : -50
        let level = min(1, max(0, (db + 50) / 50))
        DispatchQueue.main.async { self.eventSink?(["level": level]) }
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
          self.writeQueue.sync {
            // Ignore buffers from a recording that already stopped, so
            // nothing writes into a closed file.
            guard self.recordingGeneration == generation else { return }
            try? file.write(from: converted)
          }
        }
      }
      audioEngine = engine
      engine.prepare()
      try engine.start()
    } catch {
      // Never leave a tap, a running engine, an open file, or an active
      // session behind after a failed start.
      _ = stopRecording()
      audioFile = nil
      recordingStartedAt = nil
      if let url = recordingURL {
        try? FileManager.default.removeItem(at: url)
        recordingURL = nil
      }
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      throw error
    }
  }

  private func stopRecording() -> [String: Any]? {
    // Nothing recording: return nil instead of the previous take's file, so
    // a stale recording can never be sent as if it were new.
    guard audioEngine != nil else {
      recordingStartedAt = nil
      return nil
    }
    recordingGeneration += 1
    if let engine = audioEngine {
      engine.inputNode.removeTap(onBus: 0)
      if engine.isRunning { engine.stop() }
    }
    audioEngine = nil
    writeQueue.sync {}
    audioFile = nil
    let duration = recordingStartedAt.map { Date().timeIntervalSince($0) } ?? 0
    recordingStartedAt = nil
    let url = recordingURL
    recordingURL = nil
    if player == nil {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
    let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    return ["path": url.path, "duration": duration, "mime": "audio/wav", "bytes": bytes]
  }

  private func playAudio(base64: String, result: @escaping FlutterResult) {
    // Never switch the session to playback under a live recording: that
    // starves the input node and can kill the take.
    guard audioEngine == nil, liveEngine == nil, !startingRecording else {
      result(false)
      return
    }
    finishPlayback(completed: false)
    guard let data = Data(base64Encoded: base64), data.count >= 1_000 else {
      result(false)
      return
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [.duckOthers])
      try session.setActive(true, options: .notifyOthersOnDeactivation)
      let newPlayer = try AVAudioPlayer(data: data)
      guard newPlayer.duration > 0 else {
        result(false)
        return
      }
      player = newPlayer
      player?.delegate = self
      player?.prepareToPlay()
      playResult = result
      if player?.play() != true { finishPlayback(completed: false) }
    } catch {
      player = nil
      playResult = nil
      result(false)
    }
  }

  private func finishPlayback(completed: Bool) {
    player?.stop()
    player = nil
    let result = playResult
    playResult = nil
    if audioEngine == nil && liveEngine == nil {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    result?(completed)
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    // A stale player finishing late must not resolve a newer playback.
    guard player === self.player else { return }
    finishPlayback(completed: flag)
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    guard player === self.player else { return }
    finishPlayback(completed: false)
  }

  private func liveStart(generation: Int?, result: @escaping FlutterResult) {
    if let generation {
      if generation < liveOwnerGeneration {
        result(FlutterError(code: "beyond_bot_mic_stale", message: "Stale live generation", details: nil))
        return
      }
      liveOwnerGeneration = generation
    }
    liveWanted = true
    AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
      guard let self else { return }
      DispatchQueue.main.async {
        guard granted else {
          result(FlutterError(code: "beyond_bot_mic_denied", message: "Microphone permission denied", details: nil))
          return
        }
        // Closed/interrupted while the permission prompt was up:
        // the mic must not start after the user already left.
        if let generation,
           generation != self.liveOwnerGeneration || !self.liveWanted {
          result(FlutterError(code: "beyond_bot_mic_stale", message: "Live start superseded", details: nil))
          return
        }
        do { try self.beginLive(); result(true) }
        catch {
          self.liveStop()
          if self.audioEngine == nil {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
          }
          result(FlutterError(code: "beyond_bot_microphone", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func beginLive() throws {
    muted = false
    if let existing = liveEngine {
      if existing.isRunning { return }
      // Dead engine is never reused (audit 14).
      liveStop()
    }
    finishPlayback(completed: false)
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
    try session.setActive(true, options: .notifyOthersOnDeactivation)
    let engine = AVAudioEngine()
    let input = engine.inputNode
    input.removeTap(onBus: 0)
    var inputFormat = input.outputFormat(forBus: 0)
    if inputFormat.sampleRate <= 0 || inputFormat.channelCount == 0 { inputFormat = input.inputFormat(forBus: 0) }
    guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
          let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true),
          let playFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: true)
    else { throw NSError(domain: "BeyondBot", code: 2, userInfo: [NSLocalizedDescriptionKey: "No microphone input format"]) }
    var converter = AVAudioConverter(from: inputFormat, to: outFormat)
    let player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: playFormat)
    liveGeneration += 1
    let generation = liveGeneration
    // 4096-frame tap (~85ms at 48kHz) aggregates mic frames before
    // they cross the channel; Dart aggregates further for the socket.
    input.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, _ in
      guard let self, self.liveGeneration == generation, buffer.frameLength > 0 else { return }
      if converter == nil || converter!.inputFormat.sampleRate != buffer.format.sampleRate
          || converter!.inputFormat.channelCount != buffer.format.channelCount {
        converter = AVAudioConverter(from: buffer.format, to: outFormat)
      }
      guard let converter else { return }
      let ratio = 16000 / buffer.format.sampleRate
      let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
      guard let converted = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
      var supplied = false
      var error: NSError?
      converter.convert(to: converted, error: &error) { _, status in
        if supplied { status.pointee = .noDataNow; return nil }
        supplied = true; status.pointee = .haveData; return buffer
      }
      guard error == nil, converted.frameLength > 0, let channel = converted.int16ChannelData?[0] else { return }
      // Level for the pulsing circles, same decibel scale as recording.
      var sum = 0.0
      let frames = Int(converted.frameLength)
      for i in 0..<frames { let v = Double(channel[i]) / 32768.0; sum += v * v }
      let rms = sqrt(sum / Double(max(1, frames)))
      let db = rms > 0 ? 20 * log10(rms) : -50
      let level = min(1, max(0, (db + 50) / 50))
      if self.muted {
        DispatchQueue.main.async { self.eventSink?(["level": 0.0]) }
        return
      }
      let data = Data(bytes: channel, count: Int(converted.frameLength) * 2)
      let encoded = data.base64EncodedString()
      DispatchQueue.main.async { self.eventSink?(["live_pcm": encoded, "level": level]) }
    }
    engine.prepare()
    try engine.start()
    player.play()
    liveEngine = engine
    livePlayer = player
  }

  private func liveSchedule(_ data: Data) {
    guard let player = livePlayer, data.count >= 2,
          let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: true)
    else { return }
    let frames = AVAudioFrameCount(data.count / 2)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
          let channel = buffer.int16ChannelData?[0] else { return }
    buffer.frameLength = frames
    data.withUnsafeBytes { raw in
      if let base = raw.baseAddress { memcpy(channel, base, Int(frames) * 2) }
    }
    liveQueuedFrames += Int(frames)
    if !player.isPlaying { player.play() }
    player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self else { return }
        self.liveQueuedFrames = max(0, self.liveQueuedFrames - Int(frames))
        // Queue drained mid-turn: keep liveTurnStarted so the next
        // chunk plays at once; re-buffering here chopped every
        // reply at each network hiccup.
        if self.liveQueuedFrames == 0 { self.livePlaying = false }
      }
    }
  }

  private func liveFlushPending() {
    liveBufferTimer?.cancel()
    liveBufferTimer = nil
    guard !livePending.isEmpty else { return }
    let data = livePending
    livePending = Data()
    livePlaying = true
    liveTurnStarted = true
    liveSchedule(data)
  }

  private func livePlay(base64: String) {
    guard livePlayer != nil, let data = Data(base64Encoded: base64), data.count >= 2 else { return }
    if livePlaying || liveTurnStarted {
      liveSchedule(data)
      return
    }
    livePending.append(data)
    // 16800 bytes = 350ms at 24kHz Int16 mono.
    if livePending.count >= 16800 {
      liveFlushPending()
    } else if liveBufferTimer == nil {
      // Short reply tail: never hold it hostage to the threshold.
      let item = DispatchWorkItem { [weak self] in self?.liveFlushPending() }
      liveBufferTimer = item
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
    }
  }

  private func liveFlush() {
    // Barge-in: drop everything queued so the model stops mid-sentence.
    liveBufferTimer?.cancel()
    liveBufferTimer = nil
    livePending = Data()
    livePlaying = false
    liveTurnStarted = false
    liveQueuedFrames = 0
    livePlayer?.stop()
    livePlayer?.play()
  }

  private func liveStop() {
    liveGeneration += 1
    liveBufferTimer?.cancel()
    liveBufferTimer = nil
    livePending = Data()
    livePlaying = false
    liveTurnStarted = false
    liveQueuedFrames = 0
    livePlayer?.stop()
    if let engine = liveEngine {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
    }
    livePlayer = nil
    liveEngine = nil
    if audioEngine == nil && player == nil {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }
}
