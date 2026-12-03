#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data {
    let size = CGFloat(pixelSize)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Failed to create graphics context")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // macOS icon safe inset & rounded squircle
    let inset = size * 0.095
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft outer drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.022), blur: size * 0.045, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    // Base obsidian gradient
    let bgColors = [
        CGColor(red: 0.16, green: 0.06, blue: 0.09, alpha: 1.0),
        CGColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1.0)
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: size * 0.2, y: size * 0.95),
            end: CGPoint(x: size * 0.8, y: size * 0.05),
            options: []
        )
    }

    // Subtle ambient crimson glow behind disc
    let center = CGPoint(x: size * 0.5, y: size * 0.5)
    let glowColors = [
        CGColor(red: 1.0, green: 0.14, blue: 0.24, alpha: 0.42),
        CGColor(red: 1.0, green: 0.10, blue: 0.20, alpha: 0.0)
    ] as CFArray
    if let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glowGrad,
            startCenter: center,
            startRadius: size * 0.05,
            endCenter: center,
            endRadius: size * 0.46,
            options: []
        )
    }

    // Main crimson music disc
    let discRadius = size * 0.305
    let discRect = CGRect(x: center.x - discRadius, y: center.y - discRadius, width: discRadius * 2, height: discRadius * 2)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.014), blur: size * 0.04, color: CGColor(red: 0.85, green: 0.02, blue: 0.12, alpha: 0.55))
    ctx.addEllipse(in: discRect)
    ctx.clip()

    let discColors = [
        CGColor(red: 1.0, green: 0.24, blue: 0.30, alpha: 1.0),
        CGColor(red: 0.92, green: 0.03, blue: 0.14, alpha: 1.0),
        CGColor(red: 0.72, green: 0.00, blue: 0.10, alpha: 1.0)
    ] as CFArray
    if let discGrad = CGGradient(colorsSpace: colorSpace, colors: discColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            discGrad,
            start: CGPoint(x: discRect.minX, y: discRect.maxY),
            end: CGPoint(x: discRect.maxX, y: discRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Crisp concentric inner white ring (iconic YouTube Music ring)
    let ringRadius = size * 0.205
    let ringRect = CGRect(x: center.x - ringRadius, y: center.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.94))
    ctx.setLineWidth(max(1.5, size * 0.026))
    ctx.strokeEllipse(in: ringRect)

    // Centered rounded play triangle (optically shifted right slightly)
    let triSize = size * 0.175
    let offsetX = size * 0.016
    let p1 = CGPoint(x: center.x - triSize * 0.38 + offsetX, y: center.y + triSize * 0.50)
    let p2 = CGPoint(x: center.x - triSize * 0.38 + offsetX, y: center.y - triSize * 0.50)
    let p3 = CGPoint(x: center.x + triSize * 0.54 + offsetX, y: center.y)

    let triPath = CGMutablePath()
    let triCorner = size * 0.018
    triPath.move(to: CGPoint(x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2))
    triPath.addArc(tangent1End: p1, tangent2End: p3, radius: triCorner)
    triPath.addArc(tangent1End: p3, tangent2End: p2, radius: triCorner)
    triPath.addArc(tangent1End: p2, tangent2End: p1, radius: triCorner)
    triPath.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.008), blur: size * 0.02, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28))
    ctx.addPath(triPath)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.98))
    ctx.fillPath()
    ctx.restoreGState()

    // Subtle glass top highlight border inside squircle
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14))
    ctx.setLineWidth(max(1.0, size * 0.008))
    ctx.strokePath()

    ctx.restoreGState()

    guard let cgImage = ctx.makeImage() else {
        fatalError("Failed to render CGImage")
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    return png
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    let data = renderIcon(pixelSize: px)
    try data.write(to: outputDir.appendingPathComponent(filename))
}
print("Generated iconset at \(outputDir.path)")
