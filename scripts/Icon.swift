import AppKit

// Vector lettering rendered separately for each Finder and Dock resolution.
for points in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let n = points * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let body = NSBezierPath(
      roundedRect: NSRect(x: 88, y: 88, width: 848, height: 848), xRadius: 190, yRadius: 190)
    NSGradient(starting: NSColor(white: 0.22, alpha: 1), ending: NSColor(white: 0.035, alpha: 1))!
      .draw(in: body, angle: -90)
    NSColor(white: 0.36, alpha: 1).setStroke()
    body.lineWidth = 5
    body.stroke()
    func label(_ value: String, _ y: Double, _ width: Double) {
      let font = NSFont(name: "HelveticaNeue-Bold", size: 100)!
      let size = value.size(withAttributes: [.font: font])
      let type = NSFont(name: font.fontName, size: 100 * width / size.width)!
      let a: [NSAttributedString.Key: Any] = [.font: type, .foregroundColor: NSColor.white]
      value.draw(
        at: .init(
          x: (1024 - value.size(withAttributes: a).width) / 2,
          y: y - type.ascender * 0.50 + type.descender * 0.50), withAttributes: a)
    }
    if n <= 64 {
      label("RMX-", 650, 704)
      label("750", 380, 602)
    } else {
      label("RMX-750", 520, 728)
    }
    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(points)x\(points)" + (scale == 1 ? "" : "@2x") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name))
  }
}
