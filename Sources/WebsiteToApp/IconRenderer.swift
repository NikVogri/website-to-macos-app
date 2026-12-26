import AppKit
import SwiftUI

/// Turns a website's icon into one with the standard macOS shape and margins.
enum IconRenderer {
    private static let canvas: CGFloat = 1024
    private static let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    private static let platePath = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: plate).cgPath

    static func render(_ source: CGImage?, name: String) -> CGImage {
        let context = bitmap(size: Int(canvas))
        context.interpolationQuality = .high
        let look = source.map(Look.init)

        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.3))
        context.addPath(platePath)
        context.setFillColor(look?.plateColor ?? monogramColor(for: name))
        context.fillPath()
        context.restoreGState()

        context.addPath(platePath)
        context.clip()
        if let source, let look {
            let inset = look.fillsSquare ? 0 : plate.width * 0.16
            context.draw(source, in: aspectFit(source, in: plate.insetBy(dx: inset, dy: inset), fill: look.fillsSquare))
        } else {
            drawMonogram(name, in: context)
        }
        return context.makeImage()!
    }

    /// Writes an .icns file with every size macOS asks for.
    static func writeICNS(_ image: CGImage, to url: URL) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let context = bitmap(size: points * scale)
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: points * scale, height: points * scale))
                let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])
                let suffix = scale == 2 ? "@2x" : ""
                try png?.write(to: folder.appending(path: "icon_\(points)x\(points)\(suffix).png"))
            }
        }
        try Command.run("/usr/bin/iconutil", ["--convert", "icns", "--output", url.path, folder.path])
    }

    // MARK: Comparison

    /// The finished icon shrunk to a few pixels, for spotting copies of the same artwork.
    static func fingerprint(_ source: CGImage) -> [UInt8] {
        let size = 16
        let context = bitmap(size: size)
        context.interpolationQuality = .high
        context.draw(render(source, name: ""), in: CGRect(x: 0, y: 0, width: size, height: size))
        let pixels = context.data!.bindMemory(to: UInt8.self, capacity: size * size * 4)
        return Array(UnsafeBufferPointer(start: pixels, count: size * size * 4))
    }

    static func isSimilar(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        let difference = zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        return difference < a.count * 8
    }

    // MARK: Analysis

    /// How an icon should sit on the plate, judged from a small copy of it.
    private struct Look {
        let fillsSquare: Bool
        let plateColor: CGColor

        init(_ image: CGImage) {
            let size = 40
            let context = IconRenderer.bitmap(size: size)
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            let pixels = context.data!.bindMemory(to: UInt8.self, capacity: size * size * 4)
            func pixel(_ x: Int, _ y: Int) -> (r: Double, g: Double, b: Double, a: Double) {
                let p = pixels + (y * size + x) * 4
                return (Double(p[0]) / 255, Double(p[1]) / 255, Double(p[2]) / 255, Double(p[3]) / 255)
            }

            // Square artwork reaches the middle of each side and, unlike a circle, most of the way into
            // the corners. Rounded corners are fine: the plate behind them gets the artwork's own color.
            let low = size / 10, high = size - 1 - size / 10, middle = size / 2
            let probes = [pixel(1, middle), pixel(size - 2, middle), pixel(middle, 1), pixel(middle, size - 2),
                          pixel(low, low), pixel(low, high), pixel(high, low), pixel(high, high)]
            fillsSquare = image.width == image.height && probes.allSatisfy { $0.a > 0.95 }
            if fillsSquare {
                let edge = probes[2]
                plateColor = CGColor(srgbRed: edge.r, green: edge.g, blue: edge.b, alpha: 1)
                return
            }

            // A pale symbol would vanish on a white plate.
            var luminance = 0.0, coverage = 0.0
            for y in 0..<size {
                for x in 0..<size {
                    let p = pixel(x, y)  // Color is premultiplied by alpha.
                    luminance += 0.299 * p.r + 0.587 * p.g + 0.114 * p.b
                    coverage += p.a
                }
            }
            let isPale = coverage > 0 && luminance / coverage > 0.85
            plateColor = isPale ? CGColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1) : CGColor(gray: 1, alpha: 1)
        }
    }

    private static func aspectFit(_ image: CGImage, in rect: CGRect, fill: Bool) -> CGRect {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let scale = fill ? max(rect.width / width, rect.height / height) : min(rect.width / width, rect.height / height)
        let size = CGSize(width: width * scale, height: height * scale)
        return CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: Monogram

    private static func monogramColor(for name: String) -> CGColor {
        // String.hashValue changes on every launch, so add up the characters instead.
        let seed = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return NSColor(hue: CGFloat(seed % 360) / 360, saturation: 0.62, brightness: 0.68, alpha: 1).cgColor
    }

    private static func drawMonogram(_ name: String, in context: CGContext) {
        let letter = name.first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() } ?? "W"
        let descriptor = NSFont.systemFont(ofSize: 480, weight: .semibold).fontDescriptor
        let font = descriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 480) }
            ?? .systemFont(ofSize: 480, weight: .semibold)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: letter, attributes: [.font: font, .foregroundColor: NSColor.white]))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: plate.midX - bounds.midX, y: plate.midY - bounds.midY)
        CTLineDraw(line, context)
    }

    fileprivate static func bitmap(size: Int) -> CGContext {
        CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
}
