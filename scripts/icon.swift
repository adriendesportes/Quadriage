// Dessine l'icône : une feuille quadrillée, et une fenêtre d'encre posée dans l'angle haut droit.
// Usage : swift scripts/icon.swift <dossier.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform()
    t.scale(by: CGFloat(pixels) / 1024)
    t.concat()

    let sheet = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: sheet, xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x0B1F4A, 0.3)
    shadow.shadowBlurRadius = 24 * CGFloat(pixels) / 1024
    shadow.shadowOffset = NSSize(width: 0, height: -10 * CGFloat(pixels) / 1024)
    shadow.set()
    color(0xFFFFFF).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    shape.addClip()
    NSGradient(starting: color(0xFFFFFF), ending: color(0xE6EDF8))!.draw(in: sheet, angle: -90)
    // Le quadrillage fin disparaît aux petites tailles, où il ne ferait que du gris.
    if pixels >= 64 {
        color(0x7FA3DC, 0.55).setFill()
        for i in 1..<8 {
            let p = 100 + CGFloat(i) * 103
            NSRect(x: p - 3, y: 100, width: 6, height: 824).fill()
            NSRect(x: 100, y: p - 3, width: 824, height: 6).fill()
        }
    }
    color(0x2B57A6).setFill()
    let axis: CGFloat = pixels >= 64 ? 16 : 44
    NSRect(x: 512 - axis / 2, y: 100, width: axis, height: 824).fill()
    NSRect(x: 100, y: 512 - axis / 2, width: 824, height: axis).fill()

    let ink = NSRect(x: 512, y: 512, width: 412, height: 412)
    NSGradient(starting: color(0x3F74D8), ending: color(0x1B3F8F))!.draw(in: ink, angle: -90)
    if pixels >= 64 {
        color(0xFFFFFF, 0.92).setFill()
        for i in 0..<3 { NSBezierPath(ovalIn: NSRect(x: 572 + CGFloat(i) * 62, y: 812, width: 38, height: 38)).fill() }
    }
    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
