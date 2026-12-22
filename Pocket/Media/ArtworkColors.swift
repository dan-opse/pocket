import AppKit
import SwiftUI

/// Picks a few lively colors from a cover, bright enough to read on the black notch.
nonisolated enum ArtworkColors {
    static let fallback: [Color] = [.white, .gray]

    /// One small piece of the cover, as red, green and blue from 0 to 1.
    private typealias Pixel = SIMD3<Double>

    static func colors(from image: CGImage) -> [Color] {
        // Group the colorful pixels into 12 slices of the color wheel.
        var groups = [[Pixel]](repeating: [], count: 12)
        let pixels = pixels(of: image)
        for pixel in pixels {
            let color = nsColor(pixel)
            // Grays and near-blacks have no useful hue.
            guard color.saturationComponent > 0.25, color.brightnessComponent > 0.2 else { continue }
            groups[Int(color.hueComponent * 12) % 12].append(pixel)
        }

        // Biggest groups first, ignoring specks and neighbors of one already chosen.
        var chosen: [Int] = []
        for index in groups.indices.sorted(by: { groups[$0].count > groups[$1].count }) {
            let isBigEnough = groups[index].count > pixels.count / 50
            let isDistinct = chosen.allSatisfy { min(abs($0 - index), 12 - abs($0 - index)) > 1 }
            if isBigEnough, isDistinct, chosen.count < 3 { chosen.append(index) }
        }

        let averages = chosen.map { groups[$0].reduce(Pixel(), +) / Double(groups[$0].count) }
        guard let first = averages.first else { return fallback }
        // A one-color cover still gets two shades.
        if averages.count == 1 { return [readable(first), readable(first, paleness: 0.5)] }
        return averages.map { readable($0) }
    }

    /// Brightens a color, and keeps it from being so saturated that it is dim on black
    /// (pure blue, for example).
    private static func readable(_ pixel: Pixel, paleness: Double = 1) -> Color {
        let color = nsColor(pixel)
        return Color(
            hue: color.hueComponent,
            saturation: min(max(color.saturationComponent, 0.45), 0.7) * paleness,
            brightness: max(color.brightnessComponent, 0.9)
        )
    }

    private static func nsColor(_ pixel: Pixel) -> NSColor {
        NSColor(srgbRed: pixel.x, green: pixel.y, blue: pixel.z, alpha: 1)
    }

    /// Shrinks the cover to 32 by 32, which is plenty for finding its main colors.
    private static func pixels(of image: CGImage) -> [Pixel] {
        let side = 32
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return stride(from: 0, to: bytes.count, by: 4).map { start in
            Pixel(Double(bytes[start]), Double(bytes[start + 1]), Double(bytes[start + 2])) / 255
        }
    }
}
