import AppKit
// Usage: swift icon.swift <output.iconset>
let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw() {
    // 1024-point canvas; the tile follows the macOS icon grid (824 pt, 100 pt margin).
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    NSColor.black.setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 0.09, green: 0.12, blue: 0.17, alpha: 1),
               ending: NSColor(srgbRed: 0.20, green: 0.26, blue: 0.34, alpha: 1))!.draw(in: tile, angle: 90)

    // Keyboard keys, with a wiped stripe where they are clean and bright.
    let dusty = NSColor(srgbRed: 0.40, green: 0.46, blue: 0.54, alpha: 1)
    let clean = NSColor(srgbRed: 0.93, green: 0.97, blue: 1.00, alpha: 1)
    let keys = NSBezierPath()
    func key(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
        keys.append(NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: 132), xRadius: 30, yRadius: 30))
    }
    for y in [606, 446] as [CGFloat] { for c in 0..<4 { key(204 + CGFloat(c) * 161, y, 133) } }
    key(204, 286, 133); key(365, 286, 294); key(687, 286, 133)
    dusty.setFill()
    keys.fill()

    let stripe = NSBezierPath()
    stripe.move(to: NSPoint(x: 330, y: 100)); stripe.line(to: NSPoint(x: 590, y: 100))
    stripe.line(to: NSPoint(x: 850, y: 924)); stripe.line(to: NSPoint(x: 590, y: 924)); stripe.close()
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    stripe.addClip()
    NSColor(srgbRed: 0.24, green: 0.62, blue: 0.90, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 1024, height: 1024).fill()
    clean.setFill()
    keys.fill()
    NSGraphicsContext.restoreGraphicsState()
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        draw()
        let name = scale == 1 ? "icon_\(size)x\(size).png" : "icon_\(size)x\(size)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
    }
}
