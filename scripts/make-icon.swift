// Builds Resources/AppIcon.icns from the icon artwork in Resources/icon-source.png.
// The artwork is a full square; it's placed in the standard macOS icon shape (an 824 pt rounded square,
// 185 pt corners, on a 1024 pt canvas) so it sits right next to other apps' icons.
// Run from the project folder: swift scripts/make-icon.swift
import AppKit

let source = NSImage(contentsOfFile: "Resources/icon-source.png")!

func drawIcon(_ size: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        let k = size / 1024
        let tile = NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
        NSBezierPath(roundedRect: tile, xRadius: 185 * k, yRadius: 185 * k).addClip()
        source.draw(in: tile, from: .zero, operation: .sourceOver, fraction: 1)
        return true
    }
}

func png(_ img: NSImage, _ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: "build/AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! png(drawIcon(CGFloat(px)), px).write(to: iconset.appendingPathComponent(name))
    }
}
try! png(drawIcon(1024), 1024).write(to: URL(fileURLWithPath: "build/AppIcon-preview.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "wrote Resources/AppIcon.icns" : "iconutil failed")
