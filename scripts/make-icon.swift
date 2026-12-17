// Draws the app icon and packs it into Resources/AppIcon.icns (no Xcode needed).
// Usage: swift scripts/make-icon.swift   (then scripts/build-app.sh picks it up)
//
// The design (Mari's pick, 2026-12-17: "Glass window", gradient 1, window at 75%): a rounded square
// with a two-colour gradient, teal (#12B5C2) top-left to navy (#0E1430) bottom-right, and a small
// see-through "glass" window in the middle: white at 20%, a thin white edge at 60%, three dots and a
// white play triangle. Drawn on a 100-unit grid (the canvas mockup's numbers), y measured from the top.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

/// Window size as a share of the original glass window (60 × 44 units).
let windowScale: CGFloat = 0.75

func draw(_ px: Int) -> Data {
    let s = CGFloat(px), u = s / 100
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Grid units (y from the top, as in the mockup) → pixels (CoreGraphics measures y from the bottom).
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: s - y * u) }
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x * u, y: s - (y + h) * u, width: w * u, height: h * u)
    }

    // macOS icon grid: the shape fills 80% of the canvas, centred.
    let tile = r(10, 10, 80, 80)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 18 * u, cornerHeight: 18 * u, transform: nil)

    // Drop shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.025, color: rgb(0x000000, 0.35))
    ctx.addPath(tilePath); ctx.setFillColor(rgb(0x0E1430)); ctx.fillPath()
    ctx.restoreGState()

    // Two-colour gradient, top-left to bottom-right.
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let gradient = CGGradient(colorsSpace: space, colors: [rgb(0x12B5C2), rgb(0x0E1430)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: p(10, 10), end: p(90, 90), options: [])
    ctx.restoreGState()

    // The glass window, centred on (50, 49).
    let k = windowScale
    let w = 60 * k, h = 44 * k, x = 50 - w / 2, y = 49 - h / 2
    let win = r(x, y, w, h)
    let winPath = CGPath(roundedRect: win, cornerWidth: 6 * k * u, cornerHeight: 6 * k * u, transform: nil)
    ctx.addPath(winPath); ctx.setFillColor(rgb(0xFFFFFF, 0.2)); ctx.fillPath()
    ctx.addPath(winPath); ctx.setStrokeColor(rgb(0xFFFFFF, 0.6)); ctx.setLineWidth(max(u, 0.75)); ctx.strokePath()

    // Title bar dots.
    ctx.setFillColor(rgb(0xFFFFFF, 0.9))
    let dot = 1.4 * k
    for d in [5.5, 10, 14.5] as [CGFloat] {
        ctx.fillEllipse(in: r(x + d * k - dot, y + 5.5 * k - dot, dot * 2, dot * 2))
    }

    // Play triangle.
    ctx.move(to: p(50 - 4 * k, 49 - 7 * k))
    ctx.addLine(to: p(50 + 8 * k, 49 + 1 * k))
    ctx.addLine(to: p(50 - 4 * k, 49 + 9 * k))
    ctx.closePath()
    ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath()

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try proc.run(); proc.waitUntilExit()
try draw(1024).write(to: root.appendingPathComponent("Resources/AppIcon-preview.png"))
print(proc.terminationStatus == 0 ? "Wrote \(out.path)" : "iconutil failed")
