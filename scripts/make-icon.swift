// Draws OptR's app icon and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift   (from the repository root)
import AppKit

func render(_ size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS icon grid: the shape fills ~80% of the canvas.
    let inset = size * 0.1
    let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let shape = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(starting: NSColor(calibratedWhite: 0.30, alpha: 1),
               ending: NSColor(calibratedWhite: 0.13, alpha: 1))!.draw(in: shape, angle: -90)

    // A small "Run" field: a light text box with a caret and the ⌥R glyphs.
    let field = NSRect(x: rect.minX + rect.width * 0.14, y: rect.midY - rect.height * 0.13,
                       width: rect.width * 0.72, height: rect.height * 0.26)
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
    NSBezierPath(roundedRect: field, xRadius: field.height * 0.22, yRadius: field.height * 0.22).fill()

    let font = NSFont.systemFont(ofSize: field.height * 0.62, weight: .semibold)
    let text = NSAttributedString(string: "⌥R", attributes: [
        .font: font, .foregroundColor: NSColor(calibratedWhite: 0.15, alpha: 1),
    ])
    let textSize = text.size()
    let textOrigin = NSPoint(x: field.minX + field.height * 0.32, y: field.midY - textSize.height / 2)
    text.draw(at: textOrigin)

    NSColor.systemBlue.setFill()
    NSRect(x: textOrigin.x + textSize.width + field.height * 0.08, y: field.midY - field.height * 0.28,
           width: max(field.height * 0.06, 1), height: field.height * 0.56).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(CGFloat(base)).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(CGFloat(base * 2)).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! fm.createDirectory(atPath: "Resources", withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! iconutil.run()
iconutil.waitUntilExit()
try? render(512).write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
