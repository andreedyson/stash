import AppKit

func draw(_ size: Int, _ path: String, tray: Bool = false) throws {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let scale = CGFloat(size) / 100
  NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
  if !tray {
    NSColor(white: 0.069, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 5, y: 5, width: 90, height: 90), xRadius: 21, yRadius: 21)
      .fill()
  }
  for y: CGFloat in [37, 50, 63] {
    let shape = NSBezierPath()
    shape.move(to: NSPoint(x: 21, y: y))
    shape.line(to: NSPoint(x: 50, y: y - 14))
    shape.line(to: NSPoint(x: 79, y: y))
    if y == 63 {
      shape.line(to: NSPoint(x: 50, y: y + 14))
      shape.close()
    }
    (tray
      ? NSColor.black
      : y == 63 ? NSColor(srgbRed: 0.204, green: 0.827, blue: 0.60, alpha: 1) : .white).set()
    shape.lineWidth = tray ? 7 : 5
    shape.lineCapStyle = .round
    shape.lineJoinStyle = .round
    if y == 63 { shape.fill() }
    shape.stroke()
  }
  NSGraphicsContext.current = nil
  try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
for n in [16, 32, 128, 256, 512] {
  let base = "build/Stash.iconset/icon_\(n)x\(n)"
  try draw(n, base + ".png")
  try draw(n * 2, base + "@2x.png")
}
try draw(36, "build/Stash.app/Contents/Resources/Tray.png", tray: true)
