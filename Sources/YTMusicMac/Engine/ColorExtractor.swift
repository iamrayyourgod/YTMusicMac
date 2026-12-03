import AppKit
import CoreGraphics
import SwiftUI

struct DynamicPalette: Equatable {
    let primary: Color
    let secondary: Color
    let surfaceTint: Color
    let accentHex: String
    let secondaryHex: String

    static let defaultPalette = DynamicPalette(
        primary: Color(red: 0.96, green: 0.22, blue: 0.30),
        secondary: Color(red: 0.42, green: 0.36, blue: 0.90),
        surfaceTint: Color(red: 0.16, green: 0.10, blue: 0.18),
        accentHex: "#F5384D",
        secondaryHex: "#6B5CE7"
    )
}

enum ColorExtractor {
    /// Fast 16x16 CoreGraphics downsample that extracts vibrant primary & secondary
    /// accent colors from album artwork (YesPlayMusic / Apple Music style ambient glow).
    static func extractPalette(from image: NSImage) -> DynamicPalette {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .defaultPalette
        }

        let width = 16
        let height = 16
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var rawData = [UInt8](repeating: 0, count: width * height * bytesPerPixel)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rawData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .defaultPalette
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        struct Candidate {
            let r: CGFloat
            let g: CGFloat
            let b: CGFloat
            let hue: CGFloat
            let sat: CGFloat
            let bri: CGFloat
            let score: CGFloat
        }

        var candidates: [Candidate] = []
        candidates.reserveCapacity(width * height)

        for idx in stride(from: 0, to: rawData.count, by: 4) {
            let r = CGFloat(rawData[idx]) / 255.0
            let g = CGFloat(rawData[idx + 1]) / 255.0
            let b = CGFloat(rawData[idx + 2]) / 255.0
            let a = CGFloat(rawData[idx + 3]) / 255.0
            guard a > 0.5 else { continue }

            let nsColor = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
            var h: CGFloat = 0
            var s: CGFloat = 0
            var br: CGFloat = 0
            var al: CGFloat = 0
            nsColor.getHue(&h, saturation: &s, brightness: &br, alpha: &al)

            // Favor saturated mid-bright colors; penalize near-black / near-white mud
            if br < 0.14 || br > 0.96 { continue }
            let brightnessWeight = 1.0 - abs(br - 0.58) * 1.15
            let score = (s * 1.45 + 0.15) * max(0.1, brightnessWeight)
            candidates.append(Candidate(r: r, g: g, b: b, hue: h, sat: s, bri: br, score: score))
        }

        guard !candidates.isEmpty else { return .defaultPalette }

        candidates.sort { $0.score > $1.score }
        let top = candidates[0]

        // Pick a complementary / distinct secondary hue
        let second = candidates.first { cand in
            let dh = min(abs(cand.hue - top.hue), 1.0 - abs(cand.hue - top.hue))
            return dh > 0.12 && cand.sat > 0.22
        } ?? candidates[min(candidates.count - 1, 6)]

        // Normalize brightness/saturation for legible dark-mode macOS UI
        let primaryNS = NSColor(
            hue: top.hue,
            saturation: min(max(top.sat, 0.42), 0.88),
            brightness: min(max(top.bri, 0.58), 0.90),
            alpha: 1.0
        ).usingColorSpace(.sRGB) ?? NSColor.systemPink

        let secondaryNS = NSColor(
            hue: second.hue,
            saturation: min(max(second.sat, 0.36), 0.80),
            brightness: min(max(second.bri, 0.38), 0.72),
            alpha: 1.0
        ).usingColorSpace(.sRGB) ?? NSColor.systemPurple

        let tintNS = NSColor(
            hue: top.hue,
            saturation: min(max(top.sat * 0.75, 0.24), 0.58),
            brightness: 0.18,
            alpha: 1.0
        ).usingColorSpace(.sRGB) ?? NSColor.darkGray

        let hex = String(
            format: "#%02X%02X%02X",
            Int((primaryNS.redComponent * 255).rounded()),
            Int((primaryNS.greenComponent * 255).rounded()),
            Int((primaryNS.blueComponent * 255).rounded())
        )
        let secondaryHex = String(
            format: "#%02X%02X%02X",
            Int((secondaryNS.redComponent * 255).rounded()),
            Int((secondaryNS.greenComponent * 255).rounded()),
            Int((secondaryNS.blueComponent * 255).rounded())
        )

        return DynamicPalette(
            primary: Color(nsColor: primaryNS),
            secondary: Color(nsColor: secondaryNS),
            surfaceTint: Color(nsColor: tintNS),
            accentHex: hex,
            secondaryHex: secondaryHex
        )
    }
}
