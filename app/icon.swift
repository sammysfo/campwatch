// Draws the app icon: swift icon.swift <output folder>.iconset
import AppKit

let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 100
    func triangle(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ c: (CGFloat, CGFloat), _ color: NSColor) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: a.0 * scale, y: a.1 * scale))
        path.line(to: NSPoint(x: b.0 * scale, y: b.1 * scale))
        path.line(to: NSPoint(x: c.0 * scale, y: c.1 * scale))
        path.close()
        color.setFill()
        path.fill()
    }
    let tile = NSBezierPath(
        roundedRect: NSRect(x: 10 * scale, y: 10 * scale, width: 80 * scale, height: 80 * scale),
        xRadius: 18 * scale, yRadius: 18 * scale)
    NSGradient(starting: NSColor(red: 0.07, green: 0.25, blue: 0.24, alpha: 1),
               ending: NSColor(red: 0.16, green: 0.46, blue: 0.40, alpha: 1))!.draw(in: tile, angle: 90)
    triangle((22, 30), (78, 30), (50, 72), NSColor(red: 0.98, green: 0.80, blue: 0.42, alpha: 1))
    triangle((40, 30), (60, 30), (50, 52), NSColor(red: 0.07, green: 0.25, blue: 0.24, alpha: 1))
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size)@2x.png"))
}
