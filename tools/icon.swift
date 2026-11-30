// Draws the app icon (Monthlight: a month of seven by five days on deep teal, one day lit): 1024 x 1024, opaque PNG, as the App Store asks,
// with Core Graphics alone, so the icon carries no third-party artwork.
//
//   swift tools/icon.swift            writes App/Assets.xcassets/AppIcon.appiconset/Icon.png
//   swift tools/icon.swift <file>     writes the PNG to <file> instead

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha,
    ])!
}

func canvas(_ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    // Top-left origin, like the design coordinates below.
    ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)
    draw(ctx)
    return ctx.makeImage()!
}

func verticalGradient(_ ctx: CGContext, _ top: UInt32, _ bottom: UInt32) {
    let gradient = CGGradient(colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size), options: [])
}

func glow(_ ctx: CGContext, at center: CGPoint, radius: CGFloat, _ hex: UInt32, _ alpha: CGFloat) {
    let gradient = CGGradient(colorsSpace: space, colors: [color(hex, alpha), color(hex, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

/// Monthlight: a month of seven by five days on deep teal, one day lit.
func monthlight() -> CGImage {
    canvas { ctx in
        verticalGradient(ctx, 0x0B6169, 0x05333A)
        let columns = 7, rows = 5
        let pitch: CGFloat = 96, dot: CGFloat = 50
        let gridWidth = pitch * CGFloat(columns - 1) + dot
        let gridHeight = pitch * CGFloat(rows - 1) + dot
        let header: CGFloat = 34, gap: CGFloat = 62
        let left = (CGFloat(size) - gridWidth) / 2
        let top = (CGFloat(size) - (header + gap + gridHeight)) / 2
        // The month's title bar.
        ctx.setFillColor(color(0xFFFFFF, 0.9))
        ctx.addPath(CGPath(roundedRect: CGRect(x: left, y: top, width: gridWidth * 0.46, height: header),
                           cornerWidth: header / 2, cornerHeight: header / 2, transform: nil))
        ctx.fillPath()
        let lit = (column: 4, row: 2)
        let litCenter = CGPoint(x: left + pitch * CGFloat(lit.column) + dot / 2,
                                y: top + header + gap + pitch * CGFloat(lit.row) + dot / 2)
        glow(ctx, at: litCenter, radius: 300, 0xFFD27A, 0.55)
        for row in 0..<rows {
            for column in 0..<columns {
                // The month starts on the third weekday and has 31 days: leave the cells outside it dim.
                let day = row * columns + column - 2
                let inMonth = day >= 0 && day < 31
                let rect = CGRect(x: left + pitch * CGFloat(column), y: top + header + gap + pitch * CGFloat(row),
                                  width: dot, height: dot)
                if column == lit.column && row == lit.row { continue }
                ctx.setFillColor(color(0xFFFFFF, inMonth ? 0.34 : 0.1))
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 15, cornerHeight: 15, transform: nil))
                ctx.fillPath()
            }
        }
        let litRect = CGRect(x: litCenter.x - 40, y: litCenter.y - 40, width: 80, height: 80)
        let warm = CGGradient(colorsSpace: space, colors: [color(0xFFF4D6), color(0xFFC24D)] as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: litRect, cornerWidth: 24, cornerHeight: 24, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(warm, start: CGPoint(x: litRect.minX, y: litRect.minY), end: CGPoint(x: litRect.maxX, y: litRect.maxY), options: [])
        ctx.restoreGState()
    }
}

func write(_ image: CGImage, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(out, image, nil)
    guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
    print(url.path)
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let target = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
    ?? root.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset/Icon.png")
try write(monthlight(), to: target)
