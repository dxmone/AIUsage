import AppKit
import CoreGraphics
import Foundation

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/AppIcon.icns"

let specs: [(code: String, px: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024)
]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }

    let rect = CGRect(x: 0, y: 0, width: s, height: s)
    let inset = s * 0.06
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let radius = cardRect.width * 0.23
    let squircle = CGPath(roundedRect: cardRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Background gradient
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let colors = [
        CGColor(red: 0.16, green: 0.17, blue: 0.21, alpha: 1),
        CGColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: s/2, y: s), end: CGPoint(x: s/2, y: 0), options: [])
    }
    ctx.restoreGState()

    // Subtle specular border
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.strokePath()
    ctx.restoreGState()

    // Segmented radial gauge (20 ticks)
    let center = CGPoint(x: s / 2, y: s / 2 - s * 0.03)
    let outerR = s * 0.34
    let innerR = s * 0.21
    let ticks = 20
    let startDeg = 220.0
    let endDeg = -40.0

    ctx.setLineCap(.round)
    ctx.setLineWidth(max(1.4, s * 0.036))

    for i in 0..<ticks {
        let frac = Double(i) / Double(ticks - 1)
        let deg = startDeg + frac * (endDeg - startDeg)
        let rad = deg * .pi / 180.0

        let p1 = CGPoint(x: center.x + cos(rad) * innerR, y: center.y + sin(rad) * innerR)
        let p2 = CGPoint(x: center.x + cos(rad) * outerR, y: center.y + sin(rad) * outerR)

        let col: CGColor
        if frac < 0.48 {
            col = CGColor(red: 0.36, green: 0.85, blue: 0.93, alpha: 1)
        } else if frac < 0.74 {
            col = CGColor(red: 0.96, green: 0.67, blue: 0.20, alpha: 1)
        } else {
            col = CGColor(red: 0.26, green: 0.28, blue: 0.32, alpha: 1)
        }

        ctx.setStrokeColor(col)
        ctx.beginPath()
        ctx.move(to: p1)
        ctx.addLine(to: p2)
        ctx.strokePath()
    }

    // Center glowing dot
    let dotR = s * 0.055
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
    ctx.fillEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

var chunks = Data()
for spec in specs {
    if let png = renderIcon(size: spec.px) {
        chunks.append(contentsOf: spec.code.utf8)
        var chunkLen = UInt32(png.count + 8).bigEndian
        withUnsafeBytes(of: &chunkLen) { chunks.append(contentsOf: $0) }
        chunks.append(png)
    }
}

var icns = Data("icns".utf8)
var totalLen = UInt32(chunks.count + 8).bigEndian
withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
icns.append(chunks)

let outURL = URL(fileURLWithPath: outputPath)
try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outURL)
