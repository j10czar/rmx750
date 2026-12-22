import Foundation

package struct Packet {
  package let deck: Int
  package let device: String
  package var bpm: Double?
  package var beat: Int?
  package var master: Bool?
  package init?(_ bytes: [UInt8], port: Int) {
    guard bytes.count >= 36, bytes.starts(with: "Qspt1WmJOL".utf8),
      (1...6).contains(bytes[33])
    else { return nil }
    deck = Int(bytes[33])
    device = String(decoding: bytes[11..<31].prefix(while: { $0 != 0 }), as: UTF8.self)
    guard !device.isEmpty, device.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
    func number(_ range: Range<Int>) -> Int { bytes[range].reduce(0) { $0 * 256 + Int($1) } }
    guard number(34..<36) == bytes.count - 36 else { return nil }
    switch (port, bytes[10]) {
    case (50001, 0x28):
      guard bytes.count == 96, bytes[95] == bytes[33], bytes[32] == 0 else { return nil }
      let value = Double(number(90..<92)) * Double(number(84..<88)) / 104_857_600
      guard (50...240).contains(value) else { return nil }
      bpm = value
      if (1...4).contains(bytes[92]) { beat = Int(bytes[92]) - 1 }
    case (50002, 0x0a):
      guard [0xd0, 0xd4, 0x11b, 0x11c, 0x124, 0x200].contains(bytes.count),
        bytes[36] == bytes[33]
      else { return nil }
      master = bytes[0x89] & 32 != 0
    default: return nil
    }
  }
}

package struct Link {
  package init() {}
  package struct Deck {
    var source: String
    var master = false
    var status = -Double.infinity
    package var time = -Double.infinity
    package var bpm = 0.0
    package var beat = -1
  }
  private var decks = [Int: Deck]()
  package var manual: Int?
  private var observed = false
  package mutating func receive(_ p: Packet, from host: String, at t: Double) {
    let identity = host + "/" + p.device
    var d = decks[p.deck] ?? Deck(source: identity)
    if d.source != identity {
      guard t - max(d.time, d.status) >= 2 else { return }
      d = Deck(source: identity)
    }
    if let bpm = p.bpm {
      guard t - d.time > 0.15 else { return }
      d.time = t
      d.bpm = bpm
      d.beat = p.beat ?? -1
      observed = true
    } else if let master = p.master, t > d.status {
      d.status = t
      d.master = master
    }
    decks[p.deck] = d
  }
  package func selection(_ t: Double) -> (String, Deck?) {
    let fresh = decks.filter { t - $0.value.time < 2 }
    if let id = manual { return ("D\(id) " + (fresh[id] == nil ? "LOST" : "MANUAL"), fresh[id]) }
    let leaders = decks.filter { $0.value.master && t - $0.value.status < 2 }
    if leaders.count == 1, let id = leaders.keys.first {
      return ("D\(id) " + (fresh[id] == nil ? "LOST" : "MASTER"), fresh[id])
    }
    if fresh.isEmpty { return (observed ? "SYNC LOST" : "NO BEATS", nil) }
    if fresh.count == 1, leaders.isEmpty, let id = fresh.keys.first,
      let d = fresh[id], t - d.status >= 2
    {
      return ("D\(id) ONLY", d)
    }
    return ("PICK DECK", nil)
  }
}
