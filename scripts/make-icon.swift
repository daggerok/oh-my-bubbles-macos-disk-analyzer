// Draws the app icon: bubbles of different sizes seen through a magnifying glass, on a rounded square.
// Usage: swift make-icon.swift <output.png> (1024 x 1024). Run by make-icon.sh
import AppKit

let side: CGFloat = 1024
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

// the plate: the macOS icon grid leaves 100 points of air around an 824 point rounded square
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let platePath = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0, 0, 0, 0.32))
context.addPath(platePath)
context.setFillColor(color(0.10, 0.14, 0.30))
context.fillPath()
context.restoreGState()
context.saveGState()
context.addPath(platePath)
context.clip()
let sky = CGGradient(
    colorsSpace: space, colors: [color(0.16, 0.24, 0.52), color(0.07, 0.09, 0.22)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(sky, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

func bubble(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ fill: CGColor, alpha: CGFloat = 1) {
    let rect = CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)
    context.saveGState()
    context.setAlpha(alpha)
    context.addEllipse(in: rect)
    context.clip()
    context.setFillColor(fill)
    context.fill(rect)
    // light from the top left, so each bubble reads as a sphere
    let shine = CGGradient(colorsSpace: space, colors: [color(1, 1, 1, 0.42), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
    context.drawRadialGradient(
        shine, startCenter: CGPoint(x: x - r * 0.35, y: y + r * 0.4), startRadius: 0,
        endCenter: CGPoint(x: x - r * 0.2, y: y + r * 0.2), endRadius: r * 1.05, options: [])
    context.restoreGState()
    context.setStrokeColor(color(1, 1, 1, 0.35 * alpha))
    context.setLineWidth(max(r * 0.045, 2))
    context.strokeEllipse(in: rect.insetBy(dx: 1, dy: 1))
}

// small dim bubbles outside the glass: the disk before you look closely
bubble(250, 300, 46, color(0.45, 0.62, 0.95), alpha: 0.35)
bubble(800, 760, 58, color(0.62, 0.45, 0.90), alpha: 0.35)
bubble(770, 300, 34, color(0.25, 0.72, 0.70), alpha: 0.3)
bubble(240, 770, 30, color(0.95, 0.62, 0.26), alpha: 0.3)

// the handle, under the rim
let lens = CGPoint(x: 462, y: 570)
let lensRadius: CGFloat = 262
context.saveGState()
context.setLineCap(.round)
context.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: color(0, 0, 0, 0.35))
context.setStrokeColor(color(0.93, 0.95, 1.0))
context.setLineWidth(74)
context.move(to: CGPoint(x: lens.x + lensRadius * 0.74, y: lens.y - lensRadius * 0.74))
context.addLine(to: CGPoint(x: 800, y: 232))
context.strokePath()
context.restoreGState()

// the glass and the bubbles in it
let glass = CGRect(x: lens.x - lensRadius, y: lens.y - lensRadius, width: 2 * lensRadius, height: 2 * lensRadius)
context.saveGState()
context.addEllipse(in: glass)
context.clip()
context.setFillColor(color(0.20, 0.30, 0.62))
context.fill(glass)
bubble(lens.x - 62, lens.y - 22, 150, color(0.33, 0.56, 1.0))
bubble(lens.x + 132, lens.y + 96, 92, color(0.95, 0.62, 0.26))
bubble(lens.x + 108, lens.y - 112, 70, color(0.42, 0.78, 0.46))
bubble(lens.x - 58, lens.y + 176, 56, color(0.93, 0.47, 0.66))
bubble(lens.x - 196, lens.y + 128, 38, color(0.62, 0.45, 0.90))
bubble(lens.x + 10, lens.y - 204, 34, color(0.88, 0.78, 0.32))
bubble(lens.x + 206, lens.y - 22, 30, color(0.25, 0.72, 0.70))
context.restoreGState()

// the rim
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: color(0, 0, 0, 0.4))
context.setStrokeColor(color(0.93, 0.95, 1.0))
context.setLineWidth(44)
context.strokeEllipse(in: glass)
context.restoreGState()
context.setStrokeColor(color(1, 1, 1, 0.55))
context.setLineWidth(6)
context.strokeEllipse(in: glass.insetBy(dx: -19, dy: -19))
context.restoreGState()

let image = context.makeImage()!
let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: output))
