import AppKit

let dir = URL(fileURLWithPath: ".derived/AppIcon.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = base * scale
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ), let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { continue }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let shape = NSBezierPath(
      roundedRect: NSRect(x: 60, y: 60, width: 904, height: 904), xRadius: 211, yRadius: 211)
    NSGradient(
      starting: NSColor(srgbRed: 0.09, green: 0.09, blue: 0.31, alpha: 1),
      ending: NSColor(srgbRed: 0.31, green: 0.28, blue: 0.86, alpha: 1))?.draw(in: shape, angle: 65)
    for (start, end, color) in [(315, 568, NSColor.white), (223, 291, NSColor.systemMint)] {
      let path = NSBezierPath()
      path.appendArc(
        withCenter: NSPoint(x: 512, y: 512), radius: 272, startAngle: CGFloat(start),
        endAngle: CGFloat(end))
      path.lineWidth = 86
      path.lineCapStyle = .round
      color.setStroke()
      path.stroke()
    }
    let needle = NSBezierPath()
    needle.move(to: NSPoint(x: 522, y: 504))
    needle.line(to: NSPoint(x: 780, y: 245))
    needle.lineWidth = 92
    needle.lineCapStyle = .round
    NSColor.white.setStroke()
    needle.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])?.write(
      to: dir.appending(path: "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"))
  }
}
