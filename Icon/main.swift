import AppKit
import SwiftUI

// Writes every size of the app icon into the .iconset folder given as the first argument.
func gray(_ white: Double) -> NSColor { NSColor(srgbRed: white, green: white, blue: white + 0.008, alpha: 1) }

func png(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // Apple's icon grid: an 824 px tile on a 1024 px canvas.
    let unit = Double(pixels) / 1024
    let tile = CGRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
    let shape = NSBezierPath(cgPath: RoundedRectangle(cornerRadius: 186 * unit, style: .continuous).path(in: tile).cgPath)
    NSGradient(colors: [gray(0.25), gray(0.10)])!.draw(in: shape, angle: -90)
    // Small sizes need a larger mark to stay legible.
    let inset = (pixels <= 32 ? 80.0 : 140) * unit
    Glyph.draw(in: tile.insetBy(dx: inset, dy: inset), color: .white)
    return rep.representation(using: .png, properties: [:])!
}

let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size).png"))
    try png(size * 2).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size)@2x.png"))
}
