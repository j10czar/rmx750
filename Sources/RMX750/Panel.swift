import AppKit
import Station

typealias Rect = NSRect
let black = NSColor.black
let muted = NSColor(rgb: 0x98989f)
let rule = NSColor(rgb: 0x646467)
let violet = NSColor(rgb: 0x6100ed)
let white = NSColor(rgb: 0xf4f8fc)
let dim = NSColor(rgb: 0xb7b7ba)
let cyan = NSColor(rgb: 0xb99cff)
let amber = NSColor(rgb: 0xff725d)
let red = NSColor(rgb: 0xf16a57)
let slate = NSColor(rgb: 0x251944)
let metal = NSColor(rgb: 0x141416)
let line = NSColor(rgb: 0x343438)

extension NSColor {
  convenience init(rgb: Int) {
    self.init(
      srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: 1)
  }
}

enum Control: Equatable {
  case pad(Int)
  case knob(Int)
  case tool(String)
  case map(Int)
}

final class Panel: NSView {
  let unit = Instrument()
  var compact = false, pinned = true
  var resize: (() -> Void)?
  var zones = [(Rect, Control)]()
  var tracking: Control?, origin = 0.0, start = 0.0
  var focusedKnob: Int?
  var editor: NSTextField?
  var logical: CGSize {
    CGSize(width: unit.pane == .none ? 392 : unit.pane == .controller ? 1168 : 960, height: 356)
  }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() {
    for (r, c) in zones {
      if case .knob = c {
        addCursorRect(r, cursor: .resizeUpDown)
      } else {
        addCursorRect(r, cursor: .pointingHand)
      }
    }
  }
  func box(_ r: Rect, _ color: NSColor, _ control: Control? = nil) {
    color.setFill()
    r.fill()
    if let control { zones.append((r, control)) }
  }
  func text(
    _ s: String, _ r: Rect, _ size: CGFloat, _ color: NSColor = white,
    _ font: String = "HelveticaNeue-Bold", _ spacing: CGFloat = 0.3
  ) {
    var attrs: [NSAttributedString.Key: Any] = [.foregroundColor: color, .kern: spacing]
    var f = NSFont(name: font, size: size) ?? NSFont.boldSystemFont(ofSize: size)
    attrs[.font] = f
    let width = s.size(withAttributes: attrs).width
    if width > r.width - 4 {
      f = NSFont(descriptor: f.fontDescriptor, size: size * (r.width - 4) / width) ?? f
      attrs[.font] = f
    }
    let sz = s.size(withAttributes: attrs)
    s.draw(
      at: NSPoint(x: (r.midX - sz.width / 2).rounded(), y: (r.midY - sz.height / 2).rounded()),
      withAttributes: attrs)
  }
  func button(
    _ title: String, _ r: Rect, _ c: Control, _ color: NSColor = dim, _ active: Bool = false
  ) {
    box(r, active ? cyan : line, c)
    box(r.insetBy(dx: 1, dy: 1), active ? slate : metal)
    text(title, r, 11, active ? cyan : color)
  }
  private let toolsY: CGFloat = 319
  private let utilityNames = ["TAP", "MODE", "HOLD", "KILL"]
  private let hints: [NSString] = [
    "Keep above other windows", "Toggle compact view", "Settings and audio output",
    "Select tempo source or Link deck", "Enter BPM",
  ]
  func installHints() {
    removeAllToolTips()
    for (i, x) in [272.0, 306.0, 340.0].enumerated() {
      addToolTip(Rect(x: x, y: toolsY, width: 32, height: 35), owner: hints[i], userData: nil)
    }
    addToolTip(Rect(x: 18, y: 5, width: 150, height: 50), owner: hints[3], userData: nil)
    addToolTip(Rect(x: 172, y: 5, width: 204, height: 50), owner: hints[4], userData: nil)
  }
  func icon(_ symbol: String, _ x: CGFloat, _ name: String, _ on: Bool = false) {
    let r = Rect(x: x, y: toolsY, width: 32, height: 35)
    zones.append((r, .tool(name)))
    guard
      let image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
        .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
    else { return }
    let rect = Rect(
      x: round(r.midX - image.size.width / 2), y: round(r.midY - image.size.height / 2),
      width: image.size.width, height: image.size.height)
    let tinted = NSImage(size: rect.size, flipped: false) { b in
      image.draw(in: b)
      (on ? white : muted).setFill()
      b.fill(using: .sourceAtop)
      return true
    }
    tinted.draw(in: rect)
  }
  private func toolbar() {
    box(Rect(x: 0, y: 318, width: 392, height: 38), NSColor(rgb: 0x0c0c0e))
    box(Rect(x: 0, y: 318, width: 392, height: 1), line)
    for (i, item) in [(Pane.keys, "KEYS"), (.controller, "CONTROL"), (.map, "MAP")].enumerated() {
      let r = Rect(x: [10, 64, 148][i], y: toolsY, width: [54, 84, 48][i], height: 35)
      let on = unit.pane == item.0
      zones.append((r, .tool(item.1)))
      text(item.1, r, 10.5, on ? white : muted, "HelveticaNeue-Medium", 0.65)
      if on { box(.init(x: r.minX + 9, y: 318, width: r.width - 18, height: 2), violet) }
    }
    icon(pinned ? "pin.fill" : "pin", 272, "pin", pinned)
    icon(
      compact ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left", 306,
      "size")
    icon("gearshape", 340, "settings")
  }
  private func face() {
    let s = unit.state
    let status = Rect(x: 20, y: 22, width: 90, height: 21)
    let warning =
      unit.audio.error != nil || unit.status.contains("LOST") || unit.status.contains("BUSY")
      || unit.status.contains("DENIED")
    let statusColor = warning || unit.mode == 0 ? red : dim
    box(status, statusColor)
    box(status.insetBy(dx: 1, dy: 1), black)
    text(unit.status, status, 12, statusColor, "HelveticaNeue-Bold", 0.6)
    let source = Rect(x: 117, y: 22, width: 54, height: 21)
    box(source, white)
    text(unit.modeName, source, 13, black, "HelveticaNeue-Bold")
    zones.append((Rect(x: 10, y: 4, width: 164, height: 51), .tool("tempo")))
    let digits = String(format: "%.1f", s.bpm).components(separatedBy: ".")
    let whole = digits[0]
    let width = CGFloat(whole.count) * 26
    text(
      whole, Rect(x: 284 - width, y: 3, width: width, height: 56), 46, white, "HelveticaNeue", -1.3)
    text(
      "." + digits[1], Rect(x: 277, y: 13, width: 38, height: 46), 33, white, "HelveticaNeue", -0.6)
    text("BPM", Rect(x: 318, y: 31, width: 54, height: 20), 14, dim, "HelveticaNeue-Bold", 0.35)
    zones.append((Rect(x: 177, y: 4, width: 202, height: 51), .tool("bpm")))
    let title = Rect(x: 72, y: 54, width: 248, height: 57)
    text(drums[s.drum].uppercased(), title, 40, white, "HelveticaNeue", 0.2)
    zones.append((title, .tool("drums")))
    let badge = Rect(x: 20, y: 71, width: 28, height: 24)
    box(badge, line)
    box(badge.insetBy(dx: 1, dy: 1), black)
    text("4", badge, 16, dim)
    let hold = Rect(x: 313, y: 70, width: 59, height: 25)
    zones.append((hold, .pad(10)))
    text(s.hold ? "HOLD" : "FREE", hold, 12, s.hold ? red : muted, "HelveticaNeue-Bold", 0.55)
    let beat = unit.audio.beat
    let flash = unit.litUntil > now()
    box(.init(x: 14, y: 115, width: 364, height: 1), rule)
    box(.init(x: 14, y: 164, width: 364, height: 1), rule)
    for i in 0..<4 {
      let x = CGFloat(20 + i * 88)
      let active = s.division == 8 >> i
      let speed = Rect(x: x, y: 116, width: 88, height: 48)
      box(speed, active ? white : black, .pad(i + 4))
      box(.init(x: x, y: 116, width: 1, height: 48), rule)
      text(pads[i + 4], speed, 28, active ? black : white, "HelveticaNeue", 0)
      let k = [0, 6, 2, 3][i]
      zones.append((Rect(x: x, y: 171, width: 88, height: 56), .knob(k)))
      text(
        knobs[k].uppercased(), .init(x: x, y: 174, width: 88, height: 16), 11, dim,
        "HelveticaNeue-Bold", 0.6)
      text(
        unit.percent(k), .init(x: x, y: 189, width: 88, height: 32), 22, white,
        "HelveticaNeue-Medium", 0)
    }
    box(.init(x: 372, y: 116, width: 1, height: 48), rule)
    let locked = [4, 5].filter { s.waiting.contains($0) }.map { knobs[$0].uppercased() }.joined(
      separator: " + ")
    let phase =
      unit.mode == 2 && unit.lastBeat > 0
      ? String(format: "   •   %.1f s", now() - unit.lastBeat) : ""
    let timing =
      (s.division == 0 ? "BEAT" : "ROLL") + "    "
      + String(Int((60000 / s.bpm / Double(max(1, s.division))).rounded())) + " ms" + phase
    let info = unit.until > now() ? unit.note : !locked.isEmpty ? "ZERO  " + locked : timing
    box(Rect(x: 20, y: 230, width: 352, height: 21), violet)
    text(info, Rect(x: 22, y: 230, width: 348, height: 21), 12, white, "HelveticaNeue-Bold", 0.6)
    for i in 0..<4 {
      let x = CGFloat(20 + i * 88)
      let r = Rect(x: x, y: 251, width: 88, height: 44)
      zones.append((r, .pad(8 + i)))
      box(Rect(x: x, y: 251, width: 1, height: 44), line)
      text(
        utilityNames[i], r, 13, i == 3 || (i == 2 && s.hold) ? red : white, "HelveticaNeue-Medium",
        0.65)
      box(.init(x: x, y: 295, width: 88, height: 1), line)
      box(
        .init(x: x + 1, y: 111, width: 86, height: 3),
        unit.audio.mixer != nil && beat == i ? (flash ? white : violet) : black)
    }
    box(Rect(x: 372, y: 251, width: 1, height: 44), line)
    toolbar()
  }
  override func draw(_ dirtyRect: NSRect) {
    zones.removeAll(keepingCapacity: true)
    box(bounds, black)
    face()
    if unit.pane != .none {
      box(.init(x: 392, y: 0, width: logical.width - 392, height: 356), NSColor(rgb: 0x0c0c0e))
      box(.init(x: 392, y: 0, width: 1, height: 356), line)
      if unit.pane == .map {
        mapping()
      } else if unit.pane == .controller {
        controller()
      } else {
        bank()
      }
    }
  }
  func bank() {
    text("KEYBOARD", .init(x: 404, y: 3, width: 125, height: 34), 13, white)
    text("RAISE  /  LOWER", .init(x: 543, y: 3, width: 159, height: 34), 11, cyan)
    button("MIDI INPUT", .init(x: 728, y: 7, width: 105, height: 25), .tool("midi"))
    button("RESET KNOBS", .init(x: 840, y: 7, width: 105, height: 25), .tool("reset"))
    for i in 0..<8 {
      let x = CGFloat(408 + (i % 4) * 136)
      let y = CGFloat(44 + (i / 4) * 79)
      let k = order[i]
      let r = Rect(x: x, y: y, width: 129, height: 72)
      box(r, metal, .knob(k))
      let locked = unit.state.waiting.contains(k)
      let indicator = locked ? amber : cyan
      if unit.dials.active.contains(k) { box(Rect(x: x, y: y, width: 129, height: 2), indicator) }
      let center = NSPoint(x: x + 32, y: y + 36)
      let proportion = unit.state.values[k] / (k == 0 ? 12 : 1)
      for (fraction, color) in [(1.0, line), (proportion, indicator)] where fraction > 0 {
        let path = NSBezierPath()
        path.appendArc(
          withCenter: center, radius: 20, startAngle: 135, endAngle: 135 + 270 * fraction,
          clockwise: false)
        path.lineWidth = 3
        color.setStroke()
        path.stroke()
      }
      let theta = (135 + 270 * proportion) * Double.pi / 180
      let mark = NSBezierPath()
      mark.move(to: .init(x: center.x + 6 * cos(theta), y: center.y + 6 * sin(theta)))
      mark.line(to: .init(x: center.x + 16 * cos(theta), y: center.y + 16 * sin(theta)))
      white.setStroke()
      mark.lineWidth = 3
      mark.stroke()
      text(knobs[k].uppercased(), .init(x: x + 56, y: y + 7, width: 71, height: 16), 11, dim)
      text(unit.percent(k), .init(x: x + 56, y: y + 23, width: 71, height: 24), 18)
      let hint = unit.bindings.keys[i + 12] + " / " + unit.bindings.keys[i + 20]
      text(
        locked ? "ZERO " + unit.bindings.keys[k + 24].uppercased() : hint.uppercased(),
        .init(x: x + 49, y: y + 47, width: 78, height: 18), 11, locked ? amber : cyan)
    }
    for i in 0..<8 {
      let r = Rect(x: 408 + (i % 4) * 136, y: 207 + i / 4 * 55, width: 129, height: 49)
      let on =
        i < 4 ? unit.lastPad == i && now() < unit.litUntil : unit.state.division == 8 >> (i - 4)
      box(r, on ? cyan : i == unit.state.drum ? slate : line, .pad(i))
      if i == unit.state.drum { box(.init(x: r.minX, y: r.minY, width: 3, height: r.height), cyan) }
      text(
        pads[i].uppercased(), .init(x: r.minX, y: r.minY + 4, width: 129, height: 23), 16,
        on ? black : white)
      text(
        unit.bindings.keys[i].uppercased(),
        .init(x: r.minX, y: r.minY + 26, width: 129, height: 18), 12, on ? black : dim)
    }
    for i in 8..<12 {
      let name = unit.bindings.keys[i]
      button(
        pads[i].uppercased() + "   " + name.uppercased(),
        .init(x: 408 + (i - 8) * 95, y: 319, width: 89, height: 27), .pad(i), i == 11 ? red : dim)
    }
    for i in 0..<2 {
      button(
        (i == 0 ? "WHT 0" : "SPL 0") + "  " + unit.bindings.keys[28 + i].uppercased(),
        .init(x: 789 + i * 81, y: 319, width: 75, height: 27), .tool(i == 0 ? "white" : "spiral"))
    }
  }
  func mapping() {
    let midi = unit.midiTab
    button("KEYS", .init(x: 406, y: 8, width: 63, height: 25), .tool("keysTab"), dim, !midi)
    button("MIDI", .init(x: 475, y: 8, width: 63, height: 25), .tool("midiTab"), dim, midi)
    text(
      midi ? unit.hardware : "ESC ALWAYS KILLS", .init(x: 548, y: 8, width: 156, height: 25), 11,
      cyan)
    button("MIDI INPUT", .init(x: 712, y: 8, width: 107, height: 25), .tool("midi"))
    button("RESET LAYOUT", .init(x: 826, y: 8, width: 119, height: 25), .tool("layout"))
    let names = midi ? Bindings.midi : Bindings.keyboard
    let labels = midi ? unit.bindings.messages : unit.bindings.keys
    let rows = names.count / 2
    let h = midi ? 28 : 19
    for i in names.indices {
      let x = 407 + i / rows * 273
      let y = 42 + i % rows * h
      let r = Rect(x: x, y: y, width: 265, height: h - 1)
      box(r, i == unit.learning ? slate : metal, .map(i))
      text(names[i].uppercased(), Rect(x: x, y: y, width: 144, height: h - 1), 11, white)
      text(
        i == unit.learning
          ? (midi ? "MOVE / PRESS" : "PRESS KEY")
          : labels[i].isEmpty ? "—" : labels[i].uppercased(),
        Rect(x: x + 145, y: y, width: 120, height: h - 1), 11, i == unit.learning ? amber : cyan)
    }
    text(
      midi
        ? "CLICK TO LEARN   •   RIGHT CLICK TO ASSIGN   •   DUPLICATES SWAP"
        : "CLICK AN ACTION, THEN PRESS A KEY   •   DUPLICATES SWAP",
      .init(x: 401, y: 328, width: 546, height: 25), 11, dim)
  }
}
