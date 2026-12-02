// Draws the RemoteVoice app icon (original artwork) and writes a 1024×1024 PNG.
// Usage: swift make-icon.swift <out.png>   (scripts/make-icon.sh turns it into AppIcon.icns)
import AppKit
import CoreGraphics

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}
func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// 1. macOS-style squircle tile (824 pt inside a 1024 canvas) with a deep indigo → violet gradient
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: color(0x000000, 0.35))
ctx.addPath(roundedRect(tile, 185)); ctx.setFillColor(color(0x1B1F4B)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(roundedRect(tile, 185)); ctx.clip()
ctx.drawLinearGradient(gradient([color(0x23308F), color(0x5B34C9), color(0x9B4DDB)], [0, 0.6, 1]),
                       start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
// soft highlight
ctx.drawRadialGradient(gradient([color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)], [0, 1]),
                       startCenter: CGPoint(x: 330, y: 800), startRadius: 0,
                       endCenter: CGPoint(x: 330, y: 800), endRadius: 520, options: [])
ctx.restoreGState()

// 2. Sound waves to the right of the remote (voice)
ctx.saveGState()
ctx.setLineCap(.round)
let waveCenter = CGPoint(x: 560, y: 600)
for (i, radius) in [CGFloat(150), 230, 310].enumerated() {
    ctx.setStrokeColor(color(0x8FE9FF, 0.95 - CGFloat(i) * 0.25))
    ctx.setLineWidth(34 - CGFloat(i) * 4)
    ctx.addArc(center: waveCenter, radius: radius, startAngle: -.pi / 4.2, endAngle: .pi / 4.2, clockwise: false)
    ctx.strokePath()
}
ctx.restoreGState()

// 3. Stylised remote, tilted slightly
ctx.saveGState()
ctx.translateBy(x: 420, y: 500)
ctx.rotate(by: 0.16)
let body = CGRect(x: -105, y: -330, width: 210, height: 660)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 10, height: -18), blur: 30, color: color(0x000000, 0.45))
ctx.addPath(roundedRect(body, 64)); ctx.setFillColor(color(0xD9DCE3)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(roundedRect(body, 64)); ctx.clip()
ctx.drawLinearGradient(gradient([color(0xF4F5F8), color(0xC9CDD6), color(0xEDEFF3)], [0, 0.55, 1]),
                       start: CGPoint(x: body.minX, y: 0), end: CGPoint(x: body.maxX, y: 0), options: [])
ctx.restoreGState()
// clickpad
ctx.setFillColor(color(0x15161A))
ctx.fillEllipse(in: CGRect(x: -80, y: 90, width: 160, height: 160))
ctx.setStrokeColor(color(0x3A3C44)); ctx.setLineWidth(3)
ctx.strokeEllipse(in: CGRect(x: -44, y: 126, width: 88, height: 88))
// buttons
ctx.setFillColor(color(0x15161A))
for (x, y) in [(-46.0, 10.0), (46.0, 10.0), (-46.0, -78.0)] {
    ctx.fillEllipse(in: CGRect(x: x - 34, y: y - 34, width: 68, height: 68))
}
ctx.addPath(roundedRect(CGRect(x: 12, y: -190, width: 68, height: 148), 34)); ctx.fillPath()
// mic glyph on the play/pause position
ctx.setFillColor(color(0x8FE9FF))
ctx.addPath(roundedRect(CGRect(x: -56, y: -100, width: 20, height: 34), 10)); ctx.fillPath()
ctx.setStrokeColor(color(0x8FE9FF)); ctx.setLineWidth(5)
ctx.addArc(center: CGPoint(x: -46, y: -82), radius: 18, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
ctx.strokePath()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
