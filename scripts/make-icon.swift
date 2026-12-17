// Renders an SVG into an .iconset. Usage: swift scripts/make-icon.swift <icon.svg> <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
guard let icon = NSImage(contentsOfFile: CommandLine.arguments[1]) else { fatalError("Can't read \(CommandLine.arguments[1])") }
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

// No 16 or 32: at those sizes macOS misjudges the outline and puts the icon on a tile. It scales 128 down cleanly.
for points in [128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.imageInterpolation = .high
        icon.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: name))
    }
}
