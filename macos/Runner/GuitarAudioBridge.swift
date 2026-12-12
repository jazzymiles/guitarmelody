import AudioToolbox
import AVFoundation
import Cocoa
import CoreAudio
import FlutterMacOS

private struct InputDevice {
  let audioDeviceID: AudioDeviceID
  let uid: String
  let name: String
  let channels: Int

  var dictionary: [String: Any] {
    ["id": uid, "name": name, "channels": channels]
  }

  func matches(_ identifier: String) -> Bool {
    uid == identifier || String(audioDeviceID) == identifier
  }
}

private enum InputDevices {
  private static func stringProperty(_ selector: AudioObjectPropertySelector, device id: AudioDeviceID) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var raw: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &raw)
    // CoreAudio returns an owned CFString for Name and DeviceUID properties.
    guard status == noErr, let value = raw?.takeRetainedValue() as String?, !value.isEmpty else {
      return nil
    }
    return value
  }

  static func list() -> [InputDevice] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
    let defaultID = defaultInput()
    return ids.compactMap { id in
      var streams = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreamConfiguration,
        mScope: kAudioDevicePropertyScopeInput,
        mElement: kAudioObjectPropertyElementMain
      )
      var streamSize: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr,
            streamSize >= MemoryLayout<AudioBufferList>.size else { return nil }
      let allocation = UnsafeMutableRawPointer.allocate(byteCount: Int(streamSize), alignment: MemoryLayout<AudioBufferList>.alignment)
      defer { allocation.deallocate() }
      guard AudioObjectGetPropertyData(id, &streams, 0, nil, &streamSize, allocation) == noErr else { return nil }
      let buffers = UnsafeMutableAudioBufferListPointer(allocation.assumingMemoryBound(to: AudioBufferList.self))
      let count = buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
      guard count > 0 else { return nil }
      let uid = stringProperty(kAudioDevicePropertyDeviceUID, device: id) ?? String(id)
      let name = stringProperty(kAudioObjectPropertyName, device: id) ?? "Audio input"
      return InputDevice(audioDeviceID: id, uid: uid, name: name, channels: count)
    }.sorted { lhs, rhs in
      if lhs.audioDeviceID == rhs.audioDeviceID { return false }
      if lhs.audioDeviceID == defaultID { return true }
      if rhs.audioDeviceID == defaultID { return false }
      let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
      if order != .orderedSame { return order == .orderedAscending }
      return lhs.uid < rhs.uid
    }
  }

  static func defaultInput() -> AudioDeviceID {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultInputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var id = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
    return id
  }
}

final class GuitarAudioBridge: NSObject, FlutterStreamHandler {
  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private var sink: FlutterEventSink?
  private var captureEngine: AVAudioEngine?
  private var configurationObserver: NSObjectProtocol?
  private var deviceMonitor: Timer?
  private var generation = 0
  private let processingQueue = DispatchQueue(label: "guitarmelody.pitch", qos: .userInitiated)
  private lazy var playback = GuitarPlayback()

  init(messenger: FlutterBinaryMessenger) {
    methods = FlutterMethodChannel(name: "guitarmelody/audio", binaryMessenger: messenger)
    events = FlutterEventChannel(name: "guitarmelody/audio/events", binaryMessenger: messenger)
    super.init()
    events.setStreamHandler(self)
    methods.setMethodCallHandler { [weak self] call, result in self?.handle(call, result: result) }
  }

  deinit {
    stopCapture()
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    stopCapture()
    return nil
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "devices":
      result(InputDevices.list().map { $0.dictionary })
    case "start":
      let args = call.arguments as? [String: Any] ?? [:]
      let rawRequested = (args["deviceId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      let requested = (rawRequested?.isEmpty == false) ? rawRequested : nil
      let channel = args["channel"] as? Int ?? 0
      stopCapture()
      let requestGeneration = generation
      func begin(_ allowed: Bool) {
        guard requestGeneration == self.generation else {
          result(FlutterError(code: "cancelled", message: "Подключение отменено.", details: nil))
          return
        }
        guard allowed else {
          result(FlutterError(
            code: "permission",
            message: "Разрешите GuitarMelody доступ к микрофону в Системных настройках → Конфиденциальность и безопасность → Микрофон. Это разрешение нужно и для Line In.",
            details: nil
          ))
          return
        }
        self.startCapture(requestedID: requested, channel: channel, result: result)
      }
      switch AVCaptureDevice.authorizationStatus(for: .audio) {
      case .authorized:
        begin(true)
      case .notDetermined:
        AVCaptureDevice.requestAccess(for: .audio) { granted in
          DispatchQueue.main.async { begin(granted) }
        }
      default:
        begin(false)
      }
    case "stop":
      stopCapture()
      result(nil)
    case "setPlaybackSound":
      let args = call.arguments as? [String: Any] ?? [:]
      do {
        if let customPath = args["customSoundFontPath"] as? String {
          playback.setCustomSoundFont(path: customPath.isEmpty ? nil : customPath)
        }
        try playback.select(sound: args["sound"] as? String ?? "acoustic")
        result(nil)
      } catch {
        result(FlutterError(code: "playback", message: "Не удалось выбрать звук: \(error.localizedDescription)", details: nil))
      }
    case "setCustomSoundFont":
      let args = call.arguments as? [String: Any] ?? [:]
      let path = (args["path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      do {
        try playback.validateAndSetCustomSoundFont(path: (path?.isEmpty == false) ? path : nil)
        if let activeSound = args["sound"] as? String {
          try playback.select(sound: activeSound)
        }
        result(nil)
      } catch {
        result(FlutterError(code: "playback", message: error.localizedDescription, details: nil))
      }
    case "playNotes":
      let args = call.arguments as? [String: Any] ?? [:]
      do {
        try playback.play(
          notes: args["notes"] as? [Int] ?? [],
          strings: args["strings"] as? [Int],
          frets: args["frets"] as? [Int],
          duration: args["duration"] as? Double ?? 0.4,
          sound: args["sound"] as? String,
          stroke: args["stroke"] as? String
        )
        result(nil)
      } catch {
        result(FlutterError(code: "playback", message: "Не удалось воспроизвести ноты: \(error.localizedDescription)", details: nil))
      }
    case "playClick":
      let args = call.arguments as? [String: Any] ?? [:]
      do {
        try playback.playClick(accent: args["accent"] as? Bool ?? false)
        result(nil)
      } catch {
        result(FlutterError(code: "playback", message: "Не удалось воспроизвести метроном: \(error.localizedDescription)", details: nil))
      }
    case "silencePlayback":
      playback.silence()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startCapture(requestedID: String?, channel: Int, result: @escaping FlutterResult) {
    let available = InputDevices.list()
    let resolved: InputDevice?
    if let requestedID {
      resolved = available.first(where: { $0.matches(requestedID) })
    } else {
      let defaultID = InputDevices.defaultInput()
      resolved = available.first(where: { $0.audioDeviceID == defaultID }) ?? available.first
    }
    guard let device = resolved else {
      result(FlutterError(code: "device", message: "Аудиовход не найден. Подключите аудиоинтерфейс и обновите список.", details: nil))
      return
    }
    let id = device.audioDeviceID
    guard channel >= 0 && channel < device.channels else {
      result(FlutterError(code: "channel", message: "Выбранный канал отсутствует на этом аудиовходе.", details: nil))
      return
    }
    let engine = AVAudioEngine()
    let input = engine.inputNode
    guard let unit = input.audioUnit else {
      result(FlutterError(code: "device", message: "Аудиовход недоступен.", details: nil))
      return
    }
    var selected = id
    let status = AudioUnitSetProperty(
      unit,
      kAudioOutputUnitProperty_CurrentDevice,
      kAudioUnitScope_Global,
      0,
      &selected,
      UInt32(MemoryLayout<AudioDeviceID>.size)
    )
    guard status == noErr else {
      result(FlutterError(code: "device", message: "Не удалось выбрать \(device.name) (CoreAudio \(status)).", details: nil))
      return
    }
    // Selecting a device can leave the client output format at the old sample
    // rate. A capture tap must use the selected input's hardware format.
    let format = input.inputFormat(forBus: 0)
    guard format.sampleRate > 0, Int(format.channelCount) > channel,
          format.commonFormat == .pcmFormatFloat32 else {
      result(FlutterError(code: "format", message: "Аудиовход не предоставил доступный PCM-канал. Проверьте настройки интерфейса.", details: nil))
      return
    }
    let processor = PitchStreamProcessor(sampleRate: format.sampleRate)
    let requestGeneration = generation
    input.installTap(onBus: 0, bufferSize: 512, format: format) { [weak self, processor] buffer, _ in
      guard let self = self, let data = buffer.floatChannelData else { return }
      let count = Int(buffer.frameLength)
      guard count > 0, channel >= 0, channel < Int(buffer.format.channelCount) else { return }
      let stride = Int(buffer.stride)
      let samples: [Float]
      if buffer.format.isInterleaved {
        samples = (0..<count).map { data[0][$0 * stride + channel] }
      } else {
        samples = Array(UnsafeBufferPointer(start: data[channel], count: count))
      }
      // The tap owns the processor. Discard its queued work on disconnect so
      // a replacement input does not have to wait for stale FFTs to finish.
      self.processingQueue.async { [weak self, weak processor] in
        guard let processor = processor else { return }
        let packets = processor.appendAll(samples)
        guard !packets.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
          guard let self = self, self.generation == requestGeneration, self.captureEngine != nil else { return }
          for value in packets {
            self.sink?(value)
          }
        }
      }
    }
    do {
      engine.prepare()
      try engine.start()
      captureEngine = engine
      configurationObserver = NotificationCenter.default.addObserver(
        forName: .AVAudioEngineConfigurationChange,
        object: engine,
        queue: nil
      ) { [weak self, weak engine] _ in
        DispatchQueue.main.async { [weak self, weak engine] in
          guard let self = self, let engine = engine,
                self.captureEngine === engine, !engine.isRunning else { return }
          self.stopCapture()
          self.sink?(["error": "Настройки аудиовхода изменились. Подключите гитару заново."])
        }
      }
      deviceMonitor = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
        guard let self = self, self.generation == requestGeneration else { return }
        if !InputDevices.list().contains(where: { $0.uid == device.uid }) {
          self.stopCapture()
          self.sink?(["error": "Аудиоинтерфейс отключён. Подключите его и обновите список входов."])
        }
      }
      result(["deviceId": device.uid, "sampleRate": format.sampleRate, "channels": format.channelCount])
    } catch {
      input.removeTap(onBus: 0)
      engine.stop()
      result(FlutterError(code: "capture", message: "Не удалось включить аудиовход: \(error.localizedDescription)", details: nil))
    }
  }

  private func stopCapture() {
    // Also invalidate a pending permission callback when Flutter cancels
    // the event subscription before an engine has been created.
    generation += 1
    deviceMonitor?.invalidate()
    deviceMonitor = nil
    if let observer = configurationObserver { NotificationCenter.default.removeObserver(observer) }
    configurationObserver = nil
    if let engine = captureEngine {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
    }
    captureEngine = nil
  }
}
