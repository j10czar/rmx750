import CoreMIDI
import Darwin
import Foundation
import Station

final class MIDI {
  private var client = MIDIClientRef(), port = MIDIPortRef()
  private(set) var sources = [(Int32, String, MIDIEndpointRef)]()
  private(set) var selected: Int32?
  private var endpoint = MIDIEndpointRef()
  var message: ((MIDIEvent) -> Void)?
  var reset: (() -> Void)?
  var connected: Bool { endpoint != 0 }
  private var generation = 0
  init() {
    selected = UserDefaults.standard.object(forKey: "midiSource") as? Int32
    guard
      MIDIClientCreateWithBlock(
        "RMX750" as CFString, &client,
        { [weak self] _ in
          DispatchQueue.main.async { self?.refresh() }
        }) == noErr
    else { return }
    refresh()
  }
  func select(_ id: Int32?) {
    selected = id
    UserDefaults.standard.set(id, forKey: "midiSource")
    refresh()
  }
  func refresh() {
    sources = (0..<MIDIGetNumberOfSources()).compactMap { i in
      let src = MIDIGetSource(i)
      var uid: Int32 = 0
      var title: Unmanaged<CFString>?
      guard MIDIObjectGetIntegerProperty(src, kMIDIPropertyUniqueID, &uid) == 0,
        MIDIObjectGetStringProperty(src, kMIDIPropertyDisplayName, &title) == 0, let title
      else { return nil }
      return (uid, title.takeRetainedValue() as String, src)
    }
    let next = sources.first { $0.0 == selected }?.2 ?? 0
    guard next != endpoint else { return }
    generation += 1
    if port != 0 {
      MIDIPortDispose(port)
      port = 0
    }
    endpoint = 0
    reset?()
    guard next != 0 else { return }
    let current = generation
    let result = MIDIInputPortCreateWithProtocol(client, "Pads" as CFString, ._1_0, &port) {
      [weak self] list, _ in
      for packet in list.unsafeSequence() {
        var skip = 0
        for word in packet.words() {
          if skip > 0 {
            skip -= 1
            continue
          }
          skip = [0, 0, 0, 1, 1, 3, 0, 0, 1, 1, 1, 2, 2, 3, 3, 3][Int(word >> 28)]
          guard let event = MIDIEvent(word) else { continue }
          DispatchQueue.main.async {
            guard self?.generation == current else { return }
            self?.message?(event)
          }
        }
      }
    }
    if result == 0 && MIDIPortConnectSource(port, next, nil) == 0 { endpoint = next }
  }
  deinit { if client != 0 { MIDIClientDispose(client) } }
}

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) * 1e-9 }

final class Listener {
  private var readers = [DispatchSourceRead]()
  var receive: ((Packet, String, Double) -> Void)?
  var failed = Set<Int>()
  private let queue = DispatchQueue(label: "local.beats", qos: .userInteractive)
  init() {
    for port in [50001, 50002] {
      let fd = socket(AF_INET, SOCK_DGRAM, 0)
      var a = sockaddr_in()
      a.sin_len = UInt8(MemoryLayout.size(ofValue: a))
      a.sin_family = sa_family_t(AF_INET)
      a.sin_port = UInt16(port).bigEndian
      let result = withUnsafePointer(to: &a) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
          Darwin.bind(fd, $0, socklen_t($0.pointee.sa_len))
        }
      }
      guard fd >= 0, result == 0 else {
        if fd >= 0 { close(fd) }
        failed.insert(port)
        continue
      }
      let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
      source.setCancelHandler { close(fd) }
      source.setEventHandler { [weak self] in
        var address = sockaddr_in()
        var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        var bytes = [UInt8](repeating: 0, count: 1500)
        let size = withUnsafeMutablePointer(to: &address) { p in
          p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            recvfrom(fd, &bytes, 1500, MSG_DONTWAIT, $0, &n)
          }
        }
        let time = now()
        guard size > 0, address.sin_addr.s_addr != 0,
          address.sin_addr.s_addr.bigEndian >> 24 != 127,
          let packet = Packet(Array(bytes.prefix(size)), port: port)
        else { return }
        let host = String(address.sin_addr.s_addr)
        DispatchQueue.main.async { self?.receive?(packet, host, time) }
      }
      readers.append(source)
      source.resume()
    }
  }
  deinit { readers.forEach { $0.cancel() } }
}
