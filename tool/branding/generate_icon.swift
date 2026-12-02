import AppKit

// Original vector icon. Render at each target size to keep edges crisp.
for size in [16, 32, 64, 128, 256, 512, 1024] {
  let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  let context = NSGraphicsContext.current!.cgContext
  context.scaleBy(x: CGFloat(size)/1024, y: CGFloat(size)/1024)
  let background = NSBezierPath(roundedRect: NSRect(x: 60, y: 60, width: 904, height: 904), xRadius: 205, yRadius: 205)
  NSColor(calibratedRed: 0.18, green: 0.31, blue: 0.22, alpha: 1).setFill(); background.fill()
  context.saveGState()
  context.translateBy(x: 512, y: 490)
  context.rotate(by: -.pi / 7)
  let body = NSBezierPath()
  body.move(to: NSPoint(x: -88, y: 75))
  body.curve(to: NSPoint(x: -127, y: -80), controlPoint1: NSPoint(x: -220, y: 73), controlPoint2: NSPoint(x: -113, y: -38))
  body.curve(to: NSPoint(x: -185, y: -230), controlPoint1: NSPoint(x: -133, y: -129), controlPoint2: NSPoint(x: -216, y: -145))
  body.curve(to: NSPoint(x: 185, y: -230), controlPoint1: NSPoint(x: -139, y: -371), controlPoint2: NSPoint(x: 139, y: -371))
  body.curve(to: NSPoint(x: 127, y: -80), controlPoint1: NSPoint(x: 216, y: -145), controlPoint2: NSPoint(x: 133, y: -129))
  body.curve(to: NSPoint(x: 88, y: 75), controlPoint1: NSPoint(x: 113, y: -38), controlPoint2: NSPoint(x: 220, y: 73))
  body.close()
  NSColor(calibratedRed: 0.95, green: 0.91, blue: 0.76, alpha: 1).setFill(); body.fill()
  NSColor(calibratedRed: 0.82, green: 0.55, blue: 0.24, alpha: 1).setFill()
  NSBezierPath(roundedRect: NSRect(x: -29, y: 40, width: 58, height: 265), xRadius: 10, yRadius: 10).fill()
  NSBezierPath(roundedRect: NSRect(x: -48, y: 288, width: 96, height: 109), xRadius: 24, yRadius: 24).fill()
  NSColor(calibratedRed: 0.18, green: 0.31, blue: 0.22, alpha: 1).setFill()
  NSBezierPath(ovalIn: NSRect(x: -56, y: -127, width: 112, height: 112)).fill()
  NSBezierPath(roundedRect: NSRect(x: -66, y: -242, width: 132, height: 20), xRadius: 7, yRadius: 7).fill()
  for x in [-14.0, 0, 14] {
    let string = NSBezierPath(); string.move(to: NSPoint(x: x, y: -233)); string.line(to: NSPoint(x: x, y: 360)); string.lineWidth = 3
    NSColor(calibratedWhite: 1, alpha: 0.6).setStroke(); string.stroke()
  }
  context.restoreGState()
  NSGraphicsContext.restoreGraphicsState()
  let output = "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_\(size).png"
  try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
}
