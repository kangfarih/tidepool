// Draws the pixel crab icon: swift scripts/icon.swift && iconutil -c icns build/AppIcon.iconset -o AppIcon.icns
import AppKit

// The crab from CrabLoader.swift. O is the white of an eye, K is dark.
let crab = [
    ".XX..............XX.",
    "XX.X............X.XX",
    "XX.XX..OO..OO..XX.XX",
    "XXXXX..OK..KO..XXXXX",
    ".XXX....X..X....XXX.",
    "..XX..XXXXXXXX..XX..",
    "...XXXXXXXXXXXXXX...",
    "....XXXXXXXXXXXX....",
    "..XXXXXKXXXXKXXXXX..",
    ".X..XXXXKKKKXXXX..X.",
    "X..XXXXXXXXXXXXXX..X",
    "..X..XXXXXXXXXX..X..",
    ".X..X..........X..X.",
]

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

let folder = URL(fileURLWithPath: "build/AppIcon.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let side = CGFloat(pixels)
        // Apple's grid: the tile fills 824 of 1024.
        let tile = NSRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 100 / 1024, dy: side * 100 / 1024)
        color(0x0E2A33).setFill()
        NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225).fill()
        let cell = tile.width * 0.78 / CGFloat(crab[0].count)
        let left = tile.midX - cell * CGFloat(crab[0].count) / 2
        let top = tile.midY + cell * CGFloat(crab.count) / 2
        for (y, row) in crab.enumerated() {
            for (x, mark) in row.enumerated() where mark != "." {
                color(mark == "O" ? 0xFFFFFF : mark == "K" ? 0x000000 : 0xFF8A5C).setFill()
                NSRect(x: left + CGFloat(x) * cell, y: top - CGFloat(y + 1) * cell, width: cell + 0.5, height: cell + 0.5).fill()
            }
        }
        NSGraphicsContext.current?.flushGraphics()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
