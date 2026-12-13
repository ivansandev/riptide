// Renders the app icon into an .iconset folder: swift Scripts/make-icon.swift <output.iconset>
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func render(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(pixels) / 1024
    ctx.scaleBy(x: s, y: s)

    // Background tile on Apple's icon grid: 824pt square, continuous corners.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addPath(tilePath); ctx.setFillColor(CGColor(red: 0.05, green: 0.2, blue: 0.45, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let space = CGColorSpaceCreateDeviceRGB()
    let sea = CGGradient(colorsSpace: space, colors: [
        CGColor(red: 0.16, green: 0.78, blue: 0.93, alpha: 1),
        CGColor(red: 0.05, green: 0.42, blue: 0.86, alpha: 1),
        CGColor(red: 0.03, green: 0.16, blue: 0.42, alpha: 1),
    ] as CFArray, locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(sea, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 700, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // Soft swell across the lower half.
    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: 100, y: 330))
    wave.addCurve(to: CGPoint(x: 924, y: 300), control1: CGPoint(x: 360, y: 450), control2: CGPoint(x: 640, y: 180))
    wave.addLine(to: CGPoint(x: 924, y: 100)); wave.addLine(to: CGPoint(x: 100, y: 100)); wave.closeSubpath()
    ctx.addPath(wave); ctx.setFillColor(CGColor(gray: 1, alpha: 0.08)); ctx.fillPath()
    ctx.restoreGState()

    // Mouse body, seen from above (y is up in this context).
    let body = CGMutablePath()
    body.move(to: CGPoint(x: 512, y: 800))
    body.addCurve(to: CGPoint(x: 676, y: 640), control1: CGPoint(x: 614, y: 800), control2: CGPoint(x: 668, y: 740))
    body.addCurve(to: CGPoint(x: 668, y: 440), control1: CGPoint(x: 684, y: 560), control2: CGPoint(x: 660, y: 510))
    body.addCurve(to: CGPoint(x: 512, y: 224), control1: CGPoint(x: 684, y: 300), control2: CGPoint(x: 640, y: 224))
    body.addCurve(to: CGPoint(x: 356, y: 440), control1: CGPoint(x: 384, y: 224), control2: CGPoint(x: 340, y: 300))
    body.addCurve(to: CGPoint(x: 348, y: 640), control1: CGPoint(x: 364, y: 510), control2: CGPoint(x: 340, y: 560))
    body.addCurve(to: CGPoint(x: 512, y: 800), control1: CGPoint(x: 356, y: 740), control2: CGPoint(x: 410, y: 800))
    body.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: CGColor(red: 0, green: 0.08, blue: 0.25, alpha: 0.45))
    ctx.addPath(body); ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(body); ctx.clip()
    let shell = CGGradient(colorsSpace: space, colors: [CGColor(gray: 1, alpha: 1), CGColor(red: 0.86, green: 0.91, blue: 0.97, alpha: 1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(shell, start: CGPoint(x: 512, y: 800), end: CGPoint(x: 512, y: 224), options: [])
    ctx.restoreGState()

    // Button seam and wheel.
    let ink = CGColor(red: 0.05, green: 0.36, blue: 0.78, alpha: 1)
    ctx.setStrokeColor(CGColor(red: 0.05, green: 0.3, blue: 0.6, alpha: 0.28)); ctx.setLineWidth(8); ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: 512, y: 792)); ctx.addLine(to: CGPoint(x: 512, y: 716)); ctx.strokePath()
    ctx.move(to: CGPoint(x: 512, y: 568)); ctx.addLine(to: CGPoint(x: 512, y: 520)); ctx.strokePath()
    ctx.move(to: CGPoint(x: 366, y: 500))
    ctx.addQuadCurve(to: CGPoint(x: 658, y: 500), control: CGPoint(x: 512, y: 452)); ctx.strokePath()
    ctx.addPath(CGPath(roundedRect: CGRect(x: 486, y: 584, width: 52, height: 120), cornerWidth: 26, cornerHeight: 26, transform: nil))
    ctx.setFillColor(ink); ctx.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try render(points * scale).write(to: output.appendingPathComponent(name))
}
