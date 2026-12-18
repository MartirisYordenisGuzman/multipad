import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: swift generate_icon.swift <output_icns_path>\n", stderr)
    exit(1)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])

let entries: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

func renderPNG(size: Int) throws -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS squircle inset
    let pad = s * 0.088
    let cardRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = cardRect.width * 0.225
    let bgPath = CGPath(roundedRect: cardRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Deep graphite gradient background
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let bgColors = [
        CGColor(red: 0.16, green: 0.18, blue: 0.25, alpha: 1.0),
        CGColor(red: 0.07, green: 0.08, blue: 0.12, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
            end: CGPoint(x: cardRect.midX, y: cardRect.minY),
            options: []
        )
    }
    // Subtle specular sheen on top half
    let glowColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.14),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            glow,
            start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
            end: CGPoint(x: cardRect.midX, y: cardRect.midY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle bevel border
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.setLineWidth(max(1, s * 0.01))
    ctx.addPath(bgPath)
    ctx.strokePath()

    // Inner trackpad glass surface
    let tpInsetX = cardRect.width * 0.14
    let tpInsetY = cardRect.height * 0.20
    let tpRect = CGRect(
        x: cardRect.minX + tpInsetX,
        y: cardRect.minY + tpInsetY,
        width: cardRect.width - tpInsetX * 2,
        height: cardRect.height - tpInsetY * 2
    )
    let tpRadius = tpRect.width * 0.14
    let tpPath = CGPath(roundedRect: tpRect, cornerWidth: tpRadius, cornerHeight: tpRadius, transform: nil)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
    ctx.addPath(tpPath)
    ctx.fillPath()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.26))
    ctx.setLineWidth(max(1, s * 0.014))
    ctx.addPath(tpPath)
    ctx.strokePath()

    // Four glowing tactile edge bars
    let barThick = max(1.5, tpRect.width * 0.095)
    let margin = tpRect.width * 0.075
    let vLen = tpRect.height * 0.62
    let hLen = tpRect.width * 0.52

    func fillPill(_ rect: CGRect, r: CGFloat, g: CGFloat, b: CGFloat) {
        let cr = min(rect.width, rect.height) / 2
        ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: cr, cornerHeight: cr, transform: nil))
        ctx.fillPath()
    }

    // Left edge — Brightness (Amber/Orange)
    fillPill(CGRect(x: tpRect.minX + margin, y: tpRect.midY - vLen / 2, width: barThick, height: vLen), r: 1.0, g: 0.62, b: 0.16)
    // Right edge — Volume (Vibrant Blue)
    fillPill(CGRect(x: tpRect.maxX - margin - barThick, y: tpRect.midY - vLen / 2, width: barThick, height: vLen), r: 0.20, g: 0.66, b: 1.0)
    // Top edge — Keyboard Backlight (Purple)
    fillPill(CGRect(x: tpRect.midX - hLen / 2, y: tpRect.maxY - margin - barThick * 0.85, width: hLen, height: barThick * 0.85), r: 0.72, g: 0.44, b: 1.0)
    // Bottom edge — App Switcher (Mint Green)
    fillPill(CGRect(x: tpRect.midX - hLen / 2, y: tpRect.minY + margin, width: hLen, height: barThick * 0.85), r: 0.22, g: 0.86, b: 0.52)

    guard let cgImage = ctx.makeImage() else { throw NSError(domain: "IconGen", code: 2) }
    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "IconGen", code: 3)
    }
    CGImageDestinationAddImage(dest, cgImage, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "IconGen", code: 4)
    }
    return out as Data
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var cache: [Int: Data] = [:]
var body = Data()

for (osType, sz) in entries {
    let png: Data
    if let existing = cache[sz] {
        png = existing
    } else {
        png = try renderPNG(size: sz)
        cache[sz] = png
    }
    body.append(contentsOf: osType.utf8)
    appendUInt32BE(UInt32(8 + png.count), to: &body)
    body.append(png)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outputICNS)
