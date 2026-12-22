import AppKit
import Station

extension Panel {
  private func rounded(_ r: Rect, _ radius: Double, _ c: NSColor) {
    c.setFill()
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
  }
  private func disc(_ x: Double, _ y: Double, _ radius: Double, _ color: NSColor) {
    color.setFill()
    NSBezierPath(ovalIn: Rect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
      .fill()
  }
  private func stroke(_ a: CGPoint, _ b: CGPoint, _ color: NSColor, _ width: Double) {
    let p = NSBezierPath()
    p.move(to: a)
    p.line(to: b)
    p.lineWidth = width
    color.setStroke()
    p.stroke()
  }
  func controller() {
    let u = unit
    let s = u.state
    text(
      "LPD8  MK2", .init(x: 407, y: 5, width: 108, height: 37), 17, white, "HelveticaNeue-Bold", 0.6
    )
    text(u.hardware, .init(x: 520, y: 5, width: 167, height: 37), 12, u.gate.armed ? cyan : dim)
    button("MIDI INPUT", .init(x: 924, y: 10, width: 103, height: 26), .tool("midi"))
    button("RESET KNOBS", .init(x: 1035, y: 10, width: 114, height: 26), .tool("reset"))
    let casing = Rect(x: 409, y: 54, width: 741, height: 226)
    rounded(casing.offsetBy(dx: 0, dy: 5), 12, black)
    rounded(casing, 12, NSColor(rgb: 0x49505a))
    rounded(casing.insetBy(dx: 1, dy: 1), 11, NSColor(rgb: 0x22252a))
    rounded(casing.insetBy(dx: 7, dy: 7), 6, NSColor(rgb: 0x16181b))
    for x in [421.0, 1138.0] {
      for y in [66.0, 268.0] {
        disc(x, y, 3.2, black)
        stroke(.init(x: x - 1.4, y: y + 1.4), .init(x: x + 1.4, y: y - 1.4), line, 1)
      }
    }
    text(
      "LPD8", .init(x: 424, y: 69, width: 68, height: 24), 18, white, "HelveticaNeue-BoldItalic",
      0.1)
    for (i, name) in ["PROGRAM", "NOTE", "PROG CHNG", "CC"].enumerated() {
      let y = 99 + i * 41
      text(name, Rect(x: 424, y: y, width: 68, height: 13), 9, dim)
      rounded(Rect(x: 434, y: y + 15, width: 49, height: 19), 3, black)
      rounded(Rect(x: 436, y: y + 16, width: 45, height: 15), 2, NSColor(rgb: 0x44474d))
    }
    let padViolet = NSColor(rgb: 0x7951d8)
    let padRed = NSColor(rgb: 0xd76359)
    for i in 0..<8 {
      let col = i % 4
      let row = i / 4
      let x = 500 + col * 79
      let y = 70 + row * 98
      let pad = Rect(x: x, y: y + 15, width: 72, height: 73)
      let chosen = i < 4 ? i == s.drum : s.division == 8 >> (i - 4)
      let hit = i < 4 && u.lastPad == i && now() < u.litUntil
      let color = i < 4 ? cyan : padRed
      text("PAD \(i<4 ? i+5:i-3)", Rect(x: x, y: y, width: 72, height: 13), 9, dim)
      rounded(pad.insetBy(dx: -2, dy: -2), 7, black)
      rounded(
        pad, 5, hit ? white : chosen ? color : i < 4 ? padViolet : padRed.withAlphaComponent(0.68))
      rounded(
        pad.insetBy(dx: chosen ? 4 : 2, dy: chosen ? 4 : 2), 4,
        hit ? white : chosen ? (i < 4 ? slate : NSColor(rgb: 0x4b2025)) : NSColor(rgb: 0x282b32))
      text(
        pads[i].uppercased(), Rect(x: x, y: y + 28, width: 72, height: 25), 15, hit ? black : white)
      let binding = u.bindings.messages[i]
      text(
        binding.isEmpty ? "—" : binding.uppercased(), Rect(x: x, y: y + 53, width: 72, height: 18),
        11, hit ? black : color)
      zones.append((pad, .pad(i)))
      let k = order[i]
      let kx = 826 + col * 77
      let cx = Double(kx + 37)
      let cy = Double(y + 40)
      let waiting = s.waiting.contains(k)
      let raw = u.gate.positions[k]
      let arming = u.midi.connected && !u.gate.armed
      let accent = waiting || (arming && raw != 0) ? amber : cyan
      let position = s.values[k] / (k == 0 ? 12 : 1)
      func pt(_ radius: Double, _ value: Double) -> CGPoint {
        let angle = (135 + 270 * value) * Double.pi / 180
        return CGPoint(x: cx + radius * cos(angle), y: cy + radius * sin(angle))
      }
      text(knobs[k].uppercased(), Rect(x: kx, y: y, width: 74, height: 14), 10, white)
      for tick in 0...20 {
        let t = Double(tick) / 20
        stroke(pt(22, t), pt(tick % 5 == 0 ? 26 : 24, t), t <= position ? accent : line, 1.6)
      }
      disc(cx, cy + 2, 20.5, black)
      disc(cx, cy, 19, NSColor(rgb: 0x51555d))
      disc(cx, cy, 17.5, NSColor(rgb: 0x26282c))
      stroke(pt(7, position), pt(19, position), white, 2.6)
      text(u.percent(k), Rect(x: kx, y: y + 57, width: 74, height: 17), 13, accent)
      let msg = u.bindings.messages[i + 12]
      let label =
        waiting
        ? "→ ZERO"
        : arming && !msg.isEmpty
          ? (raw == 0 ? "ZERO ✓" : raw.map { "\($0) → 0" } ?? "NUDGE") : msg.isEmpty ? "—" : msg
      text(
        label, Rect(x: kx, y: y + 74, width: 74, height: 14), 10, waiting || arming ? accent : dim)
      zones.append((Rect(x: kx, y: y, width: 74, height: 90), .knob(k)))
    }
    text("UTILITIES", .init(x: 408, y: 298, width: 89, height: 39), 11, dim)
    for i in 8..<12 {
      let binding = u.bindings.messages[i]
      button(
        pads[i].uppercased() + "   " + (binding.isEmpty ? "—" : binding.uppercased()),
        .init(x: 504 + (i - 8) * 125, y: 301, width: 117, height: 32), .pad(i),
        i == 11 ? red : white)
    }
    button("EDIT MIDI", .init(x: 1027, y: 301, width: 122, height: 32), .tool("editMidi"), cyan)
  }
}
