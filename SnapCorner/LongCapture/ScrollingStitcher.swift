import AppKit
import CoreGraphics

/// A top-row-first RGBA bitmap used to compare frames of a scrolling page.
final class PixelRows {
    let width: Int
    let height: Int
    private let rowBytes: Int
    private var bytes: [UInt8]

    init?(image: CGImage) {
        let w = image.width
        let h = image.height
        let rb = w * 4
        guard w > 0, h > 0 else { return nil }
        var raw = [UInt8](repeating: 0, count: rb * h)
        let success = raw.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: rb,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard success else { return nil }
        width = w
        height = h
        rowBytes = rb
        // CGContext.draw places the image's top row at row 0 of this buffer.
        bytes = raw
    }

    func signature(row: Int) -> SIMD3<Float> {
        let clamped = clamp(row, 0, height - 1)
        let base = clamped * rowBytes
        var r: Float = 0, g: Float = 0, b: Float = 0
        var count = 0
        let step = max(1, width / 32)
        var x = 0
        while x < width {
            let offset = base + x * 4
            r += Float(bytes[offset])
            g += Float(bytes[offset + 1])
            b += Float(bytes[offset + 2])
            count += 1
            x += step
        }
        let n = Float(max(1, count))
        return SIMD3<Float>(r / n, g / n, b / n)
    }

    func signatures() -> [SIMD3<Float>] {
        (0..<height).map { signature(row: $0) }
    }

    /// A 64-bit difference hash of the luminance, for detecting an unchanged frame.
    func differenceHash() -> UInt64 {
        let cols = 9, rows = 8
        var luminance = [Float](repeating: 0, count: cols * rows)
        for row in 0..<rows {
            let y = min(height - 1, row * height / rows)
            for col in 0..<cols {
                let x = min(width - 1, col * width / cols)
                let offset = y * rowBytes + x * 4
                luminance[row * cols + col] = 0.2126 * Float(bytes[offset])
                    + 0.7152 * Float(bytes[offset + 1]) + 0.0722 * Float(bytes[offset + 2])
            }
        }
        var hash: UInt64 = 0
        var bit = 0
        for row in 0..<rows {
            for col in 0..<(cols - 1) {
                if luminance[row * cols + col] > luminance[row * cols + col + 1] {
                    hash |= (1 << UInt64(bit))
                }
                bit += 1
            }
        }
        return hash
    }
}

enum ScrollingStitcher {
    struct Result {
        let image: CGImage
        let height: Int
        let addedRows: Int
        let overlap: Int
        let unchanged: Bool
    }

    /// Fold the next viewport into the growing set of segments.
    /// `segments` are top-to-bottom; `strip` is the bottom of the current image.
    static func append(frame: CGImage, segments: inout [CGImage], strip: inout PixelRows?,
                       totalHeight: inout Int, maxHeight: Int, lastHash: inout UInt64?) -> Result? {
        guard let newRows = PixelRows(image: frame) else { return nil }
        let frameHash = newRows.differenceHash()
        if let lastHash {
            let changed = (frameHash ^ lastHash).nonzeroBitCount
            if changed <= 1 {
                return Result(image: frame, height: totalHeight, addedRows: 0, overlap: 0, unchanged: true)
            }
        }
        lastHash = frameHash
        let newSignatures = newRows.signatures()
        var overlap = 0
        var bestScore = Float.greatestFiniteMagnitude

        if let strip {
            let stripSignatures = strip.signatures()
            let maxOverlap = min(stripSignatures.count, newSignatures.count - 12,
                                 max(24, newSignatures.count - 12))
            if maxOverlap > 24 {
                let minimumOverlap = 16
                var k = minimumOverlap
                while k <= maxOverlap {
                    let step = max(1, k / 48)
                    var score: Float = 0
                    var samples = 0
                    var index = 0
                    while index < k {
                        let a = stripSignatures[stripSignatures.count - k + index]
                        let b = newSignatures[index]
                        let d = abs(a.x - b.x) + abs(a.y - b.y) + abs(a.z - b.z)
                        score += d
                        samples += 1
                        index += step
                    }
                    score /= Float(max(1, samples)) * 3
                    // A small preference for larger overlaps avoids matching a blank band.
                    score -= Float(k) / Float(maxOverlap) * 0.35
                    if score < bestScore {
                        bestScore = score
                        overlap = k
                    }
                    k += 2
                }
                if bestScore > 9.0 { overlap = 0 }
            }
        }

        if overlap > 0, overlap >= newRows.height - 2 {
            return Result(image: frame, height: totalHeight, addedRows: 0, overlap: overlap, unchanged: true)
        }

        let uniqueHeight = newRows.height - overlap
        guard uniqueHeight > 1 else {
            return Result(image: frame, height: totalHeight, addedRows: 0, overlap: overlap, unchanged: true)
        }
        guard totalHeight + uniqueHeight <= maxHeight else { return nil }
        guard let unique = frame.cropped(to: CGRect(x: 0, y: overlap, width: frame.width, height: uniqueHeight)) else {
            return nil
        }

        segments.append(unique)
        totalHeight += unique.height
        updateStrip(frame: frame, strip: &strip)
        return Result(image: frame, height: totalHeight, addedRows: unique.height, overlap: overlap, unchanged: false)
    }

    private static func updateStrip(frame: CGImage, strip: inout PixelRows?) {
        let stripHeight = min(900, frame.height)
        guard let cropped = frame.cropped(to: CGRect(x: 0, y: frame.height - stripHeight,
                                                     width: frame.width, height: stripHeight)) else { return }
        strip = PixelRows(image: cropped)
    }

    static func compose(segments: [CGImage], totalHeight: Int, width: Int) -> CGImage? {
        guard !segments.isEmpty, totalHeight > 0, width > 0 else { return nil }
        guard let context = CGContext(data: nil, width: width, height: totalHeight,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: totalHeight))
        context.translateBy(x: 0, y: CGFloat(totalHeight))
        context.scaleBy(x: 1, y: -1)
        var y: CGFloat = 0
        for segment in segments {
            let rect = CGRect(x: 0, y: y, width: CGFloat(segment.width), height: CGFloat(segment.height))
            segment.drawFlipped(in: context, rect: rect)
            y += CGFloat(segment.height)
        }
        return context.makeImage()
    }
}
