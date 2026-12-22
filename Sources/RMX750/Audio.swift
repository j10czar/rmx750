import AVFoundation
import AppKit
import DSP
import Station

struct Output: Equatable {
  let id: AudioDeviceID
  let name: String
  let rate: Double
  private static func address(_ key: UInt32, _ scope: UInt32 = kAudioObjectPropertyScopeGlobal)
    -> AudioObjectPropertyAddress
  {
    AudioObjectPropertyAddress(
      mSelector: key, mScope: scope, mElement: kAudioObjectPropertyElementMain)
  }
  private static func number<T>(_ id: UInt32, _ key: UInt32, _ initial: T) -> T {
    var a = address(key)
    var value = initial
    var n = UInt32(MemoryLayout<T>.size)
    _ = withUnsafeMutableBytes(of: &value) {
      AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0.baseAddress!)
    }
    return value
  }
  static var current: UInt32 { number(1, kAudioHardwarePropertyDefaultOutputDevice, UInt32(0)) }
  static func list() -> [Output] {
    var a = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(1, &a, 0, nil, &size) == 0, size > 0 else { return [] }
    var ids = [UInt32](repeating: 0, count: Int(size) / 4)
    guard AudioObjectGetPropertyData(1, &a, 0, nil, &size, &ids) == 0 else { return [] }
    return ids.compactMap { id in
      var scope = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
      var n: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(id, &scope, 0, nil, &n) == 0, n > 0 else { return nil }
      var name = address(kAudioObjectPropertyName)
      var title: Unmanaged<CFString>?
      n = UInt32(MemoryLayout.size(ofValue: title))
      guard AudioObjectGetPropertyData(id, &name, 0, nil, &n, &title) == 0, let title else {
        return nil
      }
      return Output(
        id: id, name: title.takeRetainedValue() as String,
        rate: number(id, kAudioDevicePropertyNominalSampleRate, 0.0))
    }
  }
}

final class Audio {
  var mixer: OpaquePointer?
  var selected: UInt32?
  var active: Output?
  var error: String?
  var available = [Output]()
  static let kit = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
    0
  ].appendingPathComponent("RMX750/Kit")
  var local = Set<Int>()
  var useLocal = !UserDefaults.standard.bool(forKey: "synth")
  private var prior: UInt64 = 0
  var beat: Int { mixer.map { Int(mixBeat($0)) } ?? 0 }
  var frames: UInt64 { mixer.map { mixFrames($0) } ?? 0 }
  func stop() {
    if let mixer { mixDestroy(mixer) }
    mixer = nil
    active = nil
    prior = 0
  }
  deinit { stop() }
  func changed() -> Bool {
    available = Output.list()
    let next = available.first { $0.id == (selected ?? Output.current) }
    defer { prior = frames }
    return (next != active && (active != nil || error == "NO OUTPUT"))
      || (mixer != nil && prior == frames)
  }
  func start() {
    stop()
    error = nil
    available = Output.list()
    guard let device = available.first(where: { $0.id == (selected ?? Output.current) }),
      (8000...384000).contains(device.rate), let m = mixCreate(device.rate)
    else {
      error = "NO OUTPUT"
      return
    }
    local.removeAll()
    if useLocal {
      for (i, name) in drums.enumerated() {
        let url = Audio.kit.appendingPathComponent(name + ".wav")
        if let pcm = try? Self.load(url) {
          mixSample(m, Int32(i), pcm, Int32(pcm.count))
          local.insert(i)
        }
      }
    }
    let status = mixStart(m, device.id)
    guard status == 0 else {
      mixDestroy(m)
      error = "AUDIO \(status)"
      return
    }
    mixer = m
    active = device
  }
  static func load(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    let f = file.processingFormat
    guard f.sampleRate >= 8000, f.sampleRate <= 384000, file.length > 0,
      Double(file.length) <= f.sampleRate * 10, f.channelCount <= 2,
      let buffer = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(file.length))
    else { throw CocoaError(.fileReadCorruptFile) }
    try file.read(into: buffer)
    guard let data = buffer.floatChannelData, buffer.frameLength > 0 else {
      throw CocoaError(.fileReadCorruptFile)
    }
    var mono = [Float]()
    for i in 0..<Int(buffer.frameLength) {
      let v = f.channelCount == 1 ? data[0][i] : (data[0][i] + data[1][i]) * 0.5
      guard v.isFinite else { throw CocoaError(.fileReadCorruptFile) }
      mono.append(max(-1, min(1, v)))
    }
    return (0..<Int(Double(mono.count) * 44100 / f.sampleRate)).map { i in
      let pos = Double(i) * f.sampleRate / 44100
      let j = Int(pos)
      return mono[j] + (mono[min(j + 1, mono.count - 1)] - mono[j]) * Float(pos - Double(j))
    }
  }
  func install(_ url: URL, slot: Int) throws {
    let pcm = try Self.load(url)
    try FileManager.default.createDirectory(at: Self.kit, withIntermediateDirectories: true)
    let tmp = Self.kit.appendingPathComponent(UUID().uuidString + ".wav")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count))!
    buffer.frameLength = buffer.frameCapacity
    buffer.floatChannelData![0].update(from: pcm, count: pcm.count)
    try AVAudioFile(forWriting: tmp, settings: format.settings).write(from: buffer)
    try Data(contentsOf: tmp).write(
      to: Self.kit.appendingPathComponent(drums[slot] + ".wav"), options: .atomic)
    useLocal = true
  }
}
