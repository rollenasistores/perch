// Draws the Perch app icon and writes Resources/Perch.icns. Run: swift scripts/make-icon.swift
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// Rounded tile with a deep gradient.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
let space = CGColorSpaceCreateDeviceRGB()
let background = CGGradient(colorsSpace: space, colors: [
    CGColor(red: 0.16, green: 0.17, blue: 0.24, alpha: 1), CGColor(red: 0.04, green: 0.04, blue: 0.07, alpha: 1),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// Warm glow under the notch.
let glow = CGGradient(colorsSpace: space, colors: [
    CGColor(red: 1, green: 0.55, blue: 0.35, alpha: 0.75), CGColor(red: 1, green: 0.45, blue: 0.4, alpha: 0),
] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 700), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 700), endRadius: 430, options: [])

// The notch, hanging from the top edge.
let notch = CGMutablePath()
let w: CGFloat = 520, h: CGFloat = 230, r: CGFloat = 78, top: CGFloat = 924
let left = 512 - w / 2, right = 512 + w / 2
notch.move(to: CGPoint(x: left - 40, y: top))
notch.addQuadCurve(to: CGPoint(x: left, y: top - 40), control: CGPoint(x: left, y: top))
notch.addLine(to: CGPoint(x: left, y: top - h + r))
notch.addQuadCurve(to: CGPoint(x: left + r, y: top - h), control: CGPoint(x: left, y: top - h))
notch.addLine(to: CGPoint(x: right - r, y: top - h))
notch.addQuadCurve(to: CGPoint(x: right, y: top - h + r), control: CGPoint(x: right, y: top - h))
notch.addLine(to: CGPoint(x: right, y: top - 40))
notch.addQuadCurve(to: CGPoint(x: right + 40, y: top), control: CGPoint(x: right, y: top))
notch.closeSubpath()
ctx.addPath(notch)
ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
ctx.fillPath()

// Equalizer bars inside the notch.
let bars: [CGFloat] = [60, 110, 80, 130, 70]
let accent = CGGradient(colorsSpace: space, colors: [
    CGColor(red: 1, green: 0.74, blue: 0.32, alpha: 1), CGColor(red: 1, green: 0.42, blue: 0.44, alpha: 1),
] as CFArray, locations: [0, 1])!
for (i, height) in bars.enumerated() {
    let x = 512 - 130 + CGFloat(i) * 58
    let bar = CGRect(x: x, y: top - h / 2 - height / 2 - 6, width: 30, height: height)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 15, cornerHeight: 15, transform: nil))
    ctx.clip()
    ctx.drawLinearGradient(accent, start: CGPoint(x: bar.midX, y: bar.maxY), end: CGPoint(x: bar.midX, y: bar.minY), options: [])
    ctx.restoreGState()
}
ctx.restoreGState()
image.unlockFocus()

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Perch.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", "Resources/Perch.icns"]
try task.run()
task.waitUntilExit()
print(task.terminationStatus == 0 ? "Wrote Resources/Perch.icns" : "iconutil failed")
