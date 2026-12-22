import DSP
import Foundation
import Station
import Testing

@Test func simultaneousDials() {
  var keys = DialKeys()
  keys.down(18, action: 12, time: 0)
  keys.down(19, action: 21, time: 0.01)
  #expect(keys.advance(0.2).isEmpty)
  #expect(keys.advance(0.251) == [7: 1, 6: -1])
  keys.up(18)
  #expect(keys.advance(0.28) == [6: -1])
  keys.clear()
  #expect(keys.advance(1).isEmpty)
}

@Test func performance() {
  var p = Performance()
  #expect(p.drum == 1 && p.bpm == 132 && !p.hold && p.values == defaults)
  p.press(4, "a")
  p.press(5, "s")
  #expect(p.division == 4)
  p.release("s")
  #expect(p.division == 8)
  p.press(10, "h")
  p.release("a")
  #expect(p.division == 8)
  p.press(7, "f")
  p.press(2, "e")
  #expect(p.division == 1 && p.drum == 2)
  p.adjust(4, 0.5)
  p.adjust(5, 0.25)
  p.press(11, "esc")
  #expect(!p.hold && p.division == 1 && p.waiting == [4, 5])
  p.release("f")
  p.adjust(7, 0)
  p.adjust(4, 0.9)
  p.adjust(5, 0.8)
  #expect(p.division == 0 && p.audible[4] == 0 && p.audible[5] == 0)
  p.adjust(4, 0)
  p.adjust(4, 0.6)
  #expect(p.audible[4] == 0.6 && p.audible[5] == 0)
  p.press(10, "h")
  p.press(6, "d")
  p.release("d")
  #expect(p.division == 2)
  p.press(10, "h")
  p.press(4, "a")
  p.blur()
  #expect(p.division == 0)
  p.press(4, "midi1")
  p.blur()
  #expect(p.division == 8)
  p.cancel()
  #expect(p.division == 0 && !p.hold)
}

@Test func hardware() throws {
  var gate = Gate()
  for i in 0..<7 { gate.move(i, 0) }
  gate.move(1, 40)
  gate.move(7, 0)
  #expect(!gate.armed)
  gate.move(1, 0)
  gate.move(2, 30)
  #expect(gate.armed)
  gate = Gate()
  #expect(!gate.armed && gate.positions.isEmpty)
  #expect(MIDIEvent(0x2090_3c00)?.value == 0)
  #expect(MIDIEvent(0x2080_3c7f)?.value == 0)
  #expect(MIDIEvent(0x20b0_117f)?.name == "CC 17")
  #expect(MIDIEvent(0x20c0_117f) == nil)
  var b = Bindings()
  #expect(Bindings.assign("q", 1, in: &b.keys) == 0)
  #expect(b.keys[0] == "w" && b.keys[1] == "q")
  let data = try JSONEncoder().encode(b)
  let decoded = try JSONDecoder().decode(Bindings.self, from: data)
  #expect(decoded.keys == b.keys)
}

@Test func tempo() {
  var tap = Tap()
  #expect(tap.push(0) == nil)
  for i in 1...7 { #expect(tap.push(Double(i) / 2) == 120) }
  #expect(tap.push(6) == nil)
  for bpm in [90, 110, 124, 128, 132, 145, 170] {
    let tracker = Tracker(48000)
    var measured = 0.0
    let signal = (0..<432000).map { i -> Float in
      let phase = (Double(i) * Double(bpm) / 2_880_000).truncatingRemainder(dividingBy: 1)
      return Float(sin(Double(i) * 0.008) * exp(-20 * phase))
    }
    signal.withUnsafeBufferPointer { tracker.push($0) { b, _ in measured = b } }
    #expect(abs(measured - Double(bpm)) < 0.6)
  }
}

private func data(_ deck: UInt8, _ master: Bool? = nil) -> [UInt8] {
  var b = [UInt8](repeating: 0, count: master == nil ? 96 : 212)
  b.replaceSubrange(0..<10, with: "Qspt1WmJOL".utf8)
  b[10] = master == nil ? 0x28 : 10
  b[11] = 65
  b[33] = deck
  b[35] = UInt8(b.count - 36)
  if let master {
    b[36] = deck
    b[137] = master ? 32 : 0
  } else {
    b[85] = 16
    b[90] = 46
    b[91] = 224
    b[92] = 1
    b[95] = deck
  }
  return b
}

@Test func link() throws {
  var link = Link()
  func add(_ d: UInt8, _ t: Double, _ master: Bool? = nil) throws {
    let p = try #require(Packet(data(d, master), port: master == nil ? 50001 : 50002))
    link.receive(p, from: "host", at: t)
  }
  for i in [0, 10, 33, 35, 95] {
    var bad = data(1)
    bad[i] = 0
    #expect(Packet(bad, port: 50001) == nil)
  }
  #expect(Packet([0, 1], port: 50001) == nil)
  var raised = data(2)
  raised[85] = 18
  let pitch = try #require(Packet(raised, port: 50001))
  #expect(pitch.bpm == 135)
  try add(1, 0)
  #expect(link.selection(0).0 == "D1 ONLY")
  try add(2, 0.2)
  #expect(link.selection(0.2).1 == nil)
  link.receive(pitch, from: "other", at: 0.4)
  try add(2, 0.5, true)
  #expect(link.selection(0.6).0 == "D2 MASTER")
  #expect(link.selection(0.6).1?.bpm == 120)
  try add(1, 0.7, true)
  #expect(link.selection(0.7).1 == nil)
  try add(2, 0.8, false)
  #expect(link.selection(0.8).0 == "D1 MASTER")
  try add(2, 1.9)
  #expect(link.selection(2.1).1 == nil)
  link.manual = 2
  #expect(link.selection(2.2).1?.bpm == 120)
  #expect(link.selection(4).1 == nil)
  try add(2, 4.2)
  #expect(link.selection(4.2).0 == "D2 MANUAL")
}

private final class Engine {
  let core: OpaquePointer
  var v = defaults
  var rate: Double
  init(_ rate: Double = 48000) {
    self.rate = rate
    core = mixCreate(rate)!
  }
  deinit { mixDestroy(core) }
  func send(
    _ division: Int32 = 0, _ hit: Int32 = -1, kill: Bool = false, bpm: Double = 120,
    time: Double = 0
  ) {
    precondition(mixSend(core, bpm, division, 1, v, hit, kill ? 1 : 0, time, 0) == 1)
  }
  func render(_ frames: Int, _ t: Double = 0) -> [Float] {
    var buffer = [Float](repeating: 0, count: frames)
    mixRender(core, &buffer, Int32(frames), t)
    return buffer
  }
  func click() { mixSample(core, 1, [0.4], 1) }
}

@Test func phaseAndSwing() {
  for d: Int32 in [1, 2, 4, 8] {
    for swing in [0.0, 0.5, 1] {
      let e = Engine()
      e.click()
      e.v[3] = 0
      e.v[2] = swing
      e.send(d)
      let step = 24000 / Int(d)
      let samples = e.render(4 * step)
      let hits = samples.indices.filter { samples[$0] > 0.1 }
      #expect(hits.count == 4)
      for (i, sample) in hits.enumerated() {
        let expected = step * i + Int(swing * Double(i % 2 * step) / 3)
        #expect(abs(sample - expected) <= 1)
      }
    }
  }
  let e = Engine()
  e.click()
  e.v[3] = 0
  e.v[2] = 1
  e.send(8)
  _ = e.render(3400)
  e.send(0)
  #expect(e.render(4000).allSatisfy { abs($0) < 0.001 })
  e.send(0, 1)
  #expect(e.render(1)[0] > 0.1)
}

@Test func recordedClick() {
  let e = Engine()
  e.click()
  e.v[3] = 0
  var errors = [Int]()
  for i in 0..<120 {
    let t = 100 + 0.5 * Double(i)
    e.send(1, time: t)
    let frames = e.render(24000, t + 0.010)
    let strikes = frames.indices.filter { frames[$0] > 0.1 }
    #expect(strikes.count == 1)
    if let strike = strikes.first { errors.append(strike - 23520) }
  }
  print(
    "120 BPM • max offset", errors.map(abs).max() ?? -1, "frames • drift",
    (errors.last ?? 0) - (errors.first ?? 0), "frames")
  #expect(errors.allSatisfy { abs($0) <= 1 })
}

@Test func releaseRoom() {
  for rate in [44100.0, 48000, 96000] {
    let e = Engine(rate)
    #expect(e.render(512).allSatisfy { $0 == 0 })
    e.v[3] = 0
    e.v[4] = 0.5
    e.v[5] = 0.25
    e.send(8, bpm: 132)
    let live = e.render(Int(rate * 0.2))
    #expect(live.allSatisfy { $0.isFinite && abs($0) <= 0.821 })
    e.v[4] = 0
    e.v[5] = 0
    e.send(kill: true)
    _ = e.render(Int(rate * 0.035))
    e.send(kill: true)
    _ = e.render(Int(rate * 0.54))
    let peak = e.render(Int(rate * 0.2)).map(abs).max() ?? 0
    print(rate, "Kill peak at 575 ms", peak)
    #expect(peak > 0.0001)
    _ = e.render(Int(rate))
    e.send(kill: true)
    #expect(e.render(4800).allSatisfy { $0 == 0 })
    e.send(0, 0)
    #expect(e.render(1000).contains { abs($0) > 0.01 })
  }
}

@Test func longSession() {
  let e = Engine()
  e.v[4] = 0.53
  e.v[5] = 0.78
  var buffer = [Float](repeating: 0, count: 48000)
  let seconds = ProcessInfo.processInfo.environment["RMX_SOAK"] != nil ? 1800 : 10
  for i in 0..<seconds {
    e.v[2] = Double(i % 8) / 8
    e.v[6] = Double(i % 9) / 8
    e.send(8, bpm: Double(80 + i % 150))
    mixRender(e.core, &buffer, 48000, Double(i))
    #expect(buffer.allSatisfy { $0.isFinite && abs($0) < 0.821 })
  }
  print("Rendered", seconds, "seconds at 48 kHz")
}
