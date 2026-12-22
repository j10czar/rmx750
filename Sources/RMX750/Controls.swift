import AVFoundation
import AppKit
import Station
import UniformTypeIdentifiers

private final class Item: NSMenuItem {
  var block: (() -> Void)?
  @objc func invoke() { block?() }
}

extension NSMenu {
  @discardableResult func add(_ name: String, _ check: Bool = false, _ action: @escaping () -> Void)
    -> NSMenuItem
  {
    let i = Item(title: name, action: #selector(Item.invoke), keyEquivalent: "")
    i.block = action
    i.target = i
    if check { i.state = .on }
    addItem(i)
    return i
  }
  func group(_ title: String) -> NSMenu {
    let m = NSMenu(title: title)
    let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    i.submenu = m
    addItem(i)
    return m
  }
}

extension Panel: NSTextFieldDelegate {
  func point(_ e: NSEvent) -> NSPoint { convert(e.locationInWindow, from: nil) }
  func zone(_ e: NSEvent) -> Control? { zones.last { $0.0.contains(point(e)) }?.1 }
  override func mouseDown(with e: NSEvent) {
    if editor != nil { finish() }
    window?.makeFirstResponder(self)
    tracking = zone(e)
    focusedKnob = nil
    switch tracking {
    case .knob(let k):
      focusedKnob = k
      origin = point(e).y
      start = unit.state.values[k]
      if e.clickCount == 2 {
        unit.adjust(k, 0)
        tracking = nil
      }
    case .pad(let i): unit.press(i, "mouse")
    case .map(let i):
      unit.blur()
      unit.learning = unit.learning == i ? nil : i
    case .tool(let name): action(name, e)
    default: window?.performDrag(with: e)
    }
    needsDisplay = true
  }
  override func mouseDragged(with e: NSEvent) {
    if case .knob(let k) = tracking {
      unit.adjust(k, start + (origin - point(e).y) / 160 * (k == 0 ? 12 : 1))
    } else if case .pad(let prev) = tracking, (4...7).contains(prev),
      case .pad(let i) = zone(e), (4...7).contains(i), i != prev
    {
      tracking = .pad(i)
      unit.press(i, "mouse")
    }
  }
  override func mouseUp(with e: NSEvent) {
    if case .pad = tracking { unit.release("mouse") }
    tracking = nil
  }
  override func rightMouseDown(with e: NSEvent) {
    guard case .map(let i) = zone(e), unit.midiTab else { return }
    let menu = NSMenu()
    menu.add("Clear") { self.unit.assign("", i, true) }
    for kind in i < 12 ? ["Note", "CC"] : ["CC"] {
      let sub = menu.group(kind)
      for base in stride(from: 0, to: 128, by: 16) {
        let group = sub.group("\(base) – \(base+15)")
        for n in base...base + 15 {
          let name = "\(kind) \(n)"
          group.add(name, unit.bindings.messages[i] == name) { self.unit.assign(name, i, true) }
        }
      }
    }
    menu.popUp(positioning: nil, at: point(e), in: self)
  }
  func arrows(_ code: UInt16) -> Bool {
    guard let k = focusedKnob, (123...126).contains(code) else { return false }
    unit.adjust(
      k, unit.state.values[k] + ((code == 124 || code == 126) ? 1 : -1) * (k == 0 ? 1 : 0.01))
    return true
  }
  func finish(_ commit: Bool = true) {
    guard let field = editor else { return }
    editor = nil
    if commit, let bpm = Double(field.stringValue.replacingOccurrences(of: ",", with: ".")),
      bpm.isFinite
    {
      unit.switchMode(0)
      unit.state.bpm = max(50, min(240, (bpm * 10).rounded() / 10))
      unit.send()
    }
    field.removeFromSuperview()
    window?.makeFirstResponder(self)
  }
  func controlTextDidEndEditing(_ obj: Notification) { finish() }
  func change(_ pane: Pane) {
    unit.pane = unit.pane == pane ? .none : pane
    unit.learning = nil
    resize?()
  }
  func action(_ name: String, _ e: NSEvent) {
    let menu = NSMenu()
    let u = unit
    let a = u.audio
    switch name {
    case "pin":
      pinned.toggle()
      resize?()
    case "size":
      compact.toggle()
      resize?()
    case "KEYS": change(.keys)
    case "CONTROL": change(.controller)
    case "MAP": change(.map)
    case "editMidi":
      u.midiTab = true
      change(.map)
    case "keysTab", "midiTab":
      u.midiTab = name == "midiTab"
      u.learning = nil
    case "reset":
      u.dials.clear()
      u.state.reset()
      u.send()
    case "white": u.press(28, "mouse")
    case "spiral": u.press(29, "mouse")
    case "layout":
      if u.midiTab {
        u.disconnect()
        u.bindings.messages = Bindings().messages
      } else {
        u.bindings.keys = Bindings().keys
      }
      u.save()
    case "bpm":
      u.blur()
      let field = NSTextField(frame: .init(x: 178, y: 6, width: 192, height: 52))
      field.stringValue = String(format: "%.1f", u.state.bpm)
      field.delegate = self
      field.alignment = .center
      field.backgroundColor = black
      field.textColor = white
      field.font = .systemFont(ofSize: 36)
      editor = field
      addSubview(field)
      field.selectText(nil)
    case "drums":
      for i in 0..<4 { menu.add(drums[i], u.state.drum == i) { u.press(i, "mouse") } }
    case "midi":
      u.midi.refresh()
      menu.add("Keyboard only", u.midi.selected == nil) { u.midi.select(nil) }
      for (id, title, _) in u.midi.sources {
        menu.add(title, u.midi.selected == id) { u.midi.select(id) }
      }
      if u.midi.sources.isEmpty {
        menu.addItem(withTitle: "No MIDI sources", action: nil, keyEquivalent: "")
      }
    case "tempo": tempo(menu)
    case "settings":
      outputs(menu.group("Audio output  ·  " + (a.active?.name ?? "Offline")))
      tempo(menu.group("Tempo source"))
      let kit = menu.group("Drum kit")
      for local in [true, false] {
        kit.add(
          local ? "Local samples (\(a.local.count)/4 loaded)" : "Synthesized drums",
          a.useLocal == local
        ) {
          a.useLocal = local
          UserDefaults.standard.set(!local, forKey: "synth")
          u.restart()
        }
      }
      kit.addItem(.separator())
      for i in 0..<4 {
        kit.add("Replace " + drums[i] + "…") {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.wav, .aiff, .audio]
          panel.message =
            "Choose a mono or stereo sound up to ten seconds long. This replaces the local copy."
          panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do {
              try a.install(url, slot: i)
              UserDefaults.standard.set(false, forKey: "synth")
              u.restart()
            } catch { u.display("INVALID SAMPLE", 3) }
          }
        }
      }
      kit.add("Show local kit") {
        try? FileManager.default.createDirectory(at: Audio.kit, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Audio.kit)
      }
      menu.add("Reset knobs") {
        u.state.reset()
        u.send()
      }
      menu.addItem(.separator())
      menu.add(a.mixer == nil ? "Start audio" : "Emergency mute") {
        if a.mixer == nil { u.restart() } else { u.silence() }
      }
      menu.add("Quit RMX-750") { NSApp.terminate(nil) }
    default: break
    }
    if menu.items.count > 0 {
      u.blur()
      tracking = nil
      menu.popUp(positioning: nil, at: point(e), in: self)
    }
  }
  func outputs(_ menu: NSMenu) {
    let u = unit
    let a = u.audio
    menu.add("Follow Mac output", a.selected == nil) {
      a.selected = nil
      u.restart()
    }
    menu.addItem(.separator())
    for d in Output.list() {
      menu.add(d.name, a.selected == d.id) {
        a.selected = d.id
        u.restart()
      }
    }
  }
  func tempo(_ menu: NSMenu) {
    let u = unit
    menu.add("Tap", u.mode == 0) { u.switchMode(0) }
    let auto = menu.group("Auto • audio source")
    auto.add("Mac system audio") { u.auto(nil) }
    for d in AVCaptureDevice.DiscoverySession(
      deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
    ).devices {
      auto.add(d.localizedName) { u.auto(d) }
    }
    let link = menu.group("Link • deck")
    for id in 0...6 {
      let deck: Int? = id == 0 ? nil : id
      link.add(id == 0 ? "Follow master" : "Deck \(id)", deck == u.link.manual) {
        u.link.manual = deck
        UserDefaults.standard.set(deck, forKey: "manualDeck")
        if u.mode != 2 || u.listener?.failed.isEmpty == false {
          u.switchMode(2)
        } else {
          u.lastBeat = 0
          u.sync()
        }
      }
    }
    if u.mode == 2 {
      menu.add("Retry Link") { u.switchMode(2) }
      if u.listener?.failed.contains(50002) == true {
        menu.addItem(withTitle: "Player status port unavailable", action: nil, keyEquivalent: "")
      }
    }
  }
}
