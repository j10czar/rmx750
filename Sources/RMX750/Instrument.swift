import AVFoundation
import AppKit
import DSP
import Station

enum Pane { case none, keys, controller, map }

final class Instrument {
  var state = Performance()
  let audio = Audio(), midi = MIDI()
  var gate = Gate()
  var bindings = Bindings()
  var mode = 0, autoStatus = "NO AUDIO"
  var link = Link(), listener: Listener?, capture: Capture?
  var tap = Tap()
  var pane = Pane.none, midiTab = false
  var learning: Int?
  var note = "", until = 0.0
  var lastBeat = 0.0, lastStatus = "LINK OFF", lastReport = 0.0
  var lastPad = -1, litUntil = 0.0
  var heldMIDI = Set<String>()
  var dials = DialKeys()
  var keyDowns = Set<UInt16>()
  var refresh: (() -> Void)?
  var modeName: String { ["TAP", "AUTO", "LINK"][mode] }
  var status: String {
    if let error = audio.error { return error }
    if mode == 1 { return autoStatus }
    if mode == 2 { return listener?.failed.contains(50001) == true ? "PORT BUSY" : lastStatus }
    return "LINK OFF"
  }
  var hardware: String {
    if !midi.connected { return midi.selected == nil ? "NO MIDI" : "MIDI LOST" }
    if gate.armed { return "MIDI LIVE" }
    let n = bindings.messages.suffix(8).filter { !$0.isEmpty }.count
    return n < 8 ? "MAP KNOBS  \(n)/8" : "ZERO  \(gate.positions.values.filter{$0==0}.count)/8"
  }
  init() {
    if let data = UserDefaults.standard.data(forKey: "layout"),
      let b = try? JSONDecoder().decode(Bindings.self, from: data), b.keys.count == 30,
      b.messages.count == 20
    {
      bindings = b
    }
    link.manual = UserDefaults.standard.object(forKey: "manualDeck") as? Int
    midi.reset = { [weak self] in self?.disconnect() }
    midi.message = { [weak self] e in self?.input(e) }
    audio.start()
    send()
  }
  func display(_ s: String, _ duration: Double = 1.6) {
    note = s
    until = now() + duration
    refresh?()
  }
  func send(_ hit: Int = -1, kill: Bool = false, beat: Link.Deck? = nil) {
    if let m = audio.mixer,
      mixSend(
        m, state.bpm, Int32(state.division), Int32(state.drum), state.audible, Int32(hit),
        kill ? 1 : 0, beat?.time ?? 0, Int32(beat?.beat ?? -1)) == 0
    {
      silence()
      display("QUEUE FULL • STOPPED")
    }
    refresh?()
  }
  func silence() {
    audio.stop()
    dials.clear()
    keyDowns.removeAll()
    state.cancel()
    state.adjust(4, 0)
    state.adjust(5, 0)
    gate = Gate()
    heldMIDI.removeAll()
    audio.error = "MUTED"
    refresh?()
  }
  func restart() {
    silence()
    audio.start()
    send()
  }
  func disconnect() {
    state.cancel()
    if gate.armed {
      state.reset(zero: true)
      send(kill: true)
      state.reset()
    }
    gate = Gate()
    heldMIDI.removeAll()
    send()
  }
  func tick() {
    if mode == 2 { sync() }
    if mode == 1 && now() - lastReport > 2 && ["LOCKED", "SCANNING"].contains(autoStatus) {
      autoStatus = "NO AUDIO"
    }
    if audio.error != "MUTED", audio.changed() { restart() }
  }
  func switchMode(_ index: Int) {
    listener = nil
    capture?.stop()
    capture = nil
    mode = index
    lastBeat = 0
    autoStatus = "NO AUDIO"
    let manual = link.manual
    link = Link()
    link.manual = manual
    tap = Tap()
    if mode == 2 {
      let l = Listener()
      listener = l
      l.receive = { [weak self, weak l] p, host, t in
        guard let self, let l, self.listener === l else { return }
        self.link.receive(p, from: host, at: t)
        self.sync()
      }
      sync()
      if l.failed.contains(50001) {
        display("UDP 50001 BUSY", 4)
      } else if l.failed.contains(50002) {
        display("NO STATUS • UDP 50002 BUSY", 4)
      }
    }
    send()
  }
  func sync() {
    let (label, d) = link.selection(now())
    lastStatus = label
    if let d, d.time != lastBeat {
      lastBeat = d.time
      state.bpm = d.bpm
      send(beat: d)
    }
    if d == nil { lastBeat = 0 }
  }
  func auto(_ device: AVCaptureDevice?) {
    switchMode(1)
    let c = Capture()
    capture = c
    autoStatus = "SCANNING"
    lastReport = now()
    c.update = { [weak self, weak c] s, b in
      guard let self, let c, self.capture === c else { return }
      self.autoStatus = s
      self.lastReport = now()
      if b > 0 {
        self.state.bpm = b
        self.send()
      }
    }
    c.start(input: device)
  }
  func press(_ i: Int, _ id: String) {
    switch i {
    case 8:
      if mode != 0 { switchMode(0) }
      if let bpm = tap.push(now()) { state.bpm = bpm }
    case 9:
      switchMode((mode + 1) % 3)
      return
    case 12..<28:
      let index = order[(i - 12) % 8]
      adjust(index, state.values[index] + (index == 0 ? 1 : 0.01) * (i < 20 ? 1 : -1))
      return
    case 28, 29:
      dials.cancel(i - 24)
      adjust(i - 24, 0)
      return
    case 11:
      dials.cancel(4)
      dials.cancel(5)
      state.press(i, id)
    default: state.press(i, id)
    }
    if i < 4 {
      lastPad = i
      litUntil = now() + 0.115
    }
    send(i < 4 ? i : -1, kill: i == 11)
  }
  func release(_ id: String) {
    state.release(id)
    send()
  }
  func turnHeldKeys() {
    let steps = dials.advance(now())
    guard !steps.isEmpty else { return }
    for (i, step) in steps {
      state.adjust(i, state.values[i] + Double(step) * (i == 0 ? 1 : 0.01))
    }
    display(dialReadout)
    send()
  }
  var dialReadout: String {
    let active = dials.active
    return active.map { i in
      let short = ["PIT", "DRUM", "SWG", "REV", "WHT", "SPL", "MOD", "NOISE"]
      return (active.count == 1 ? knobs[i].uppercased() : short[i]) + " " + percent(i)
        + (state.waiting.contains(i) ? " ↘" : "")
    }.joined(separator: "   ")
  }
  func blur() {
    dials.clear()
    state.blur()
    keyDowns.removeAll()
    send()
  }
  func adjust(_ i: Int, _ v: Double) {
    state.adjust(i, v)
    let suffix = state.waiting.contains(i) ? "   →  ZERO" : ""
    display(knobs[i].uppercased() + "   " + percent(i) + suffix)
    send()
  }
  func percent(_ i: Int) -> String {
    let n = Int((state.values[i] * (i == 0 ? 100.0 / 12 : 100)).rounded())
    return (i == 0 && n > 0 ? "+" : "") + String(n) + "%"
  }
  func input(_ e: MIDIEvent) {
    if midiTab, let i = learning {
      if i >= 12 && !e.name.hasPrefix("CC") {
        display("MOVE A CC KNOB")
        return
      }
      if i >= 12 || e.value > 0 { assign(e.name, i, true) }
      return
    }
    guard let i = bindings.messages.firstIndex(of: e.name) else { return }
    if i >= 12 {
      let index = order[i - 12]
      let was = gate.armed
      gate.move(index, e.value)
      if gate.armed && !was {
        state.cancel()
        state.reset(zero: true)
        send(kill: true)
      } else if gate.armed {
        adjust(index, Double(e.value) / 127 * (index == 0 ? 12 : 1))
      }
      return
    }
    guard gate.armed || i == 11 else { return }
    let id = "midi" + e.name
    if e.value == 0 {
      heldMIDI.remove(id)
      release(id)
    } else if heldMIDI.insert(id).inserted {
      press(i, id)
    }
  }
  func save() {
    learning = nil
    UserDefaults.standard.set(try? JSONEncoder().encode(bindings), forKey: "layout")
    blur()
    state.cancel()
    send()
  }
  func assign(_ name: String, _ index: Int, _ isMidi: Bool) {
    let other: Int?
    if isMidi {
      disconnect()
      other = Bindings.assign(name, index, in: &bindings.messages)
    } else {
      other = Bindings.assign(name, index, in: &bindings.keys)
    }
    save()
    if let other {
      display("SWAPPED • " + (isMidi ? Bindings.midi : Bindings.keyboard)[other].uppercased(), 3)
    } else {
      display(name.isEmpty ? "CLEARED" : "BOUND  " + name.uppercased())
    }
  }
  func handle(_ e: NSEvent) -> Bool {
    let id = "key\(e.keyCode)"
    if e.type == .keyUp {
      dials.up(e.keyCode)
      if keyDowns.remove(e.keyCode) != nil {
        release(id)
        return true
      }
      return false
    }
    if e.keyCode == 53 {
      if !e.isARepeat {
        learning = nil
        press(11, id)
      }
      return true
    }
    guard e.modifierFlags.intersection([.command, .control, .option]).isEmpty,
      let raw = e.characters(byApplyingModifiers: [])?.lowercased(), !raw.isEmpty
    else { return false }
    let key = (e.modifierFlags.contains(.shift) ? "⇧" : "") + (raw == " " ? "space" : raw)
    if let i = learning, !midiTab {
      if !e.isARepeat,
        raw.first?.isLetter == true || raw.first?.isNumber == true || raw == " "
          || "[]-=/.,'".contains(raw)
      {
        assign(key, i, false)
      }
      return true
    }
    guard let index = bindings.keys.firstIndex(of: key) else { return false }
    if e.isARepeat || keyDowns.contains(e.keyCode) { return true }
    if (12..<28).contains(index) { dials.down(e.keyCode, action: index, time: now()) }
    keyDowns.insert(e.keyCode)
    press(index, id)
    if dials.active.count > 1 { display(dialReadout) }
    return true
  }
}
