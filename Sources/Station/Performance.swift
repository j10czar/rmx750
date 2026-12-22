import Foundation

package let drums = ["Kick", "Snare", "Clap", "Hi Hat"]
package let knobs = [
  "Pitch", "Drum Vol", "Swing", "Reverb", "White", "Spiral Up", "Mod", "Noise Vol",
]
package let order = [7, 6, 4, 5, 1, 0, 2, 3]
package let pads = drums + ["1/8", "1/4", "1/2", "1/1", "Tap", "Mode", "Hold", "Kill"]
package let defaults: [Double] = [0, 0.65, 0, 0.12, 0, 0, 0, 0.38]

package struct Performance {
  package init() {}
  package var values = defaults
  package var drum = 1
  package var bpm = 132.0
  package private(set) var hold = false
  package private(set) var waiting: Set<Int> = []
  private var latch = 0
  private var held: [(String, Int)] = []
  package var division: Int { hold ? latch : held.last?.1 ?? 0 }
  package var audible: [Double] {
    var result = values
    for i in waiting { result[i] = 0 }
    return result
  }
  package mutating func adjust(_ i: Int, _ value: Double) {
    let factor = i == 0 ? 1.0 : 100
    values[i] = (max(0, min(i == 0 ? 12 : 1, value)) * factor).rounded() / factor
    if values[i] == 0 { waiting.remove(i) }
  }
  package mutating func press(_ action: Int, _ id: String) {
    if action < 4 {
      drum = action
    } else if action < 8 {
      release(id)
      let speed = 8 >> (action - 4)
      held.append((id, speed))
      if hold { latch = speed }
    } else if action == 10 {
      latch = hold ? 0 : division
      hold.toggle()
      if !hold { held.removeAll() }
    } else if action == 11 {
      hold = false
      latch = 0
      for i in 4...5 where values[i] > 0 { waiting.insert(i) }
    }
  }
  package mutating func release(_ id: String) { held.removeAll { $0.0 == id } }
  package mutating func blur() { held.removeAll { !$0.0.hasPrefix("midi") } }
  package mutating func cancel() {
    held.removeAll()
    hold = false
    latch = 0
  }
  package mutating func reset(zero: Bool = false) {
    values = zero ? Array(repeating: 0, count: 8) : defaults
    waiting.removeAll()
  }
}

package struct Tap {
  package init() {}
  private var times = [Double]()
  package mutating func push(_ t: Double) -> Double? {
    if t - (times.last ?? t) > 1.6 { times.removeAll() }
    times.append(t)
    if times.count > 5 { times.removeFirst() }
    guard let first = times.first, t > first else { return nil }
    return min(240, max(50, (600 * Double(times.count - 1) / (t - first)).rounded() / 10))
  }
}

package struct Gate {
  package init() {}
  package private(set) var positions = [Int: Int]()
  package private(set) var armed = false
  package mutating func move(_ index: Int, _ raw: Int) {
    positions[index] = raw
    if !armed { armed = (0..<8).allSatisfy { positions[$0] == 0 } }
  }
}

package struct Bindings: Codable {
  package init() {}
  package static let keyboard =
    pads + order.map { knobs[$0] + " +" } + order.map { knobs[$0] + " −" } + [
      "Zero White", "Zero Spiral",
    ]
  package static let midi = pads + order.map { knobs[$0] }
  package var keys =
    ["q", "w", "e", "r", "a", "s", "d", "f", "t", "m", "h", "esc"] + (1...8).map(String.init)
    + (1...8).map { "⇧" + String($0) } + ["z", "x"]
  package var messages = Array(repeating: "", count: 20)
  package static func assign(_ binding: String, _ index: Int, in list: inout [String]) -> Int? {
    let other = binding.isEmpty ? nil : list.firstIndex(of: binding)
    if let j = other, j != index { list[j] = list[index] }
    list[index] = binding
    return other == index ? nil : other
  }
}

package struct MIDIEvent {
  package let name: String
  package let value: Int
  package init?(_ word: UInt32) {
    let type = (word >> 20) & 15
    guard word >> 28 == 2, [8, 9, 11].contains(type) else { return nil }
    let number = (word >> 8) & 255
    guard number < 128, word & 255 < 128 else { return nil }
    name = (type == 11 ? "CC " : "Note ") + String(number)
    value = type == 8 ? 0 : Int(word & 127)
  }
}

// Keep directions from key-down so changing Shift for another key cannot
// reverse a held dial. Each physical key has its own repeat deadline.
package struct DialKeys {
  private struct Key {
    var action: Int
    var due: Double
  }
  private var held = [UInt16: Key]()
  package init() {}
  package mutating func down(_ code: UInt16, action: Int, time: Double) {
    held[code] = Key(action: action, due: time + 0.24)
  }
  package mutating func up(_ code: UInt16) { held[code] = nil }
  package mutating func cancel(_ index: Int) {
    held = held.filter { order[($0.value.action - 12) % 8] != index }
  }
  package mutating func clear() { held.removeAll() }
  package var active: [Int] {
    order.filter { index in held.values.contains { order[($0.action - 12) % 8] == index } }
  }
  package mutating func advance(_ time: Double) -> [Int: Int] {
    var steps = [Int: Int]()
    for (code, var key) in held where time >= key.due {
      let index = order[(key.action - 12) % 8]
      let interval = index == 0 ? 0.12 : 0.025
      let count = min(3, Int((time - key.due) / interval) + 1)
      steps[index, default: 0] += count * (key.action < 20 ? 1 : -1)
      key.due = max(time + 0.001, key.due + Double(count) * interval)
      held[code] = key
    }
    return steps
  }
}
