import AppKit
import CoreGraphics

var failures = 0
func check(_ condition: Bool, _ name: String) {
    if condition { print("ok   \(name)") }
    else { print("FAIL \(name)"); failures += 1 }
}

func sample(_ image: CGImage, _ x: Int, _ y: Int) -> (Int, Int, Int) {
    guard let one = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return (-1, -1, -1) }
    var pixel = [UInt8](repeating: 0, count: 4)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
}

// MARK: - Filenames

var config = Config()
config.nameFormat = 0
config.appNamePrefix = true
let fixed = Date(timeIntervalSince1970: 0)
let name = config.makeFileName(date: fixed, app: "Safari")
check(name.hasPrefix("Safari_"), "file name gets the app prefix")
check(name.contains("1970-01-01_"), "file name uses the selected pattern")
check(Config.sanitizeAppName("My: App?.app") == "My App", "app names are sanitized")

// MARK: - Top-down pixels

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let small = CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
small.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
small.fill(CGRect(x: 0, y: 0, width: 10, height: 5))
small.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
small.fill(CGRect(x: 0, y: 5, width: 10, height: 5))
let smallImage = small.makeImage()!
let rows = PixelRows(image: smallImage)!
check(rows.signature(row: 0).x > 200, "row 0 is the top row")
check(rows.signature(row: 9).z > 200, "the last row is the bottom row")
check(smallImage.pixelColor(at: CGPoint(x: 5, y: 0))!.hexRGB == "#FF0000", "pixelColor uses top-left coordinates")

// MARK: - Stitching

let pageWidth = 300, pageHeight = 2000
let pageContext = CGContext(data: nil, width: pageWidth, height: pageHeight, bitsPerComponent: 8, bytesPerRow: 0,
                            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
pageContext.setFillColor(CGColor(srgbRed: 0.98, green: 0.98, blue: 0.98, alpha: 1))
pageContext.fill(CGRect(x: 0, y: 0, width: 300, height: 2000))
for index in 0..<100 {
    let y = CGFloat(index * 20)
    pageContext.setFillColor(CGColor(srgbRed: CGFloat((index * 37) % 255) / 255,
                                     green: CGFloat((index * 91) % 255) / 255,
                                     blue: CGFloat((index * 53) % 255) / 255, alpha: 1))
    pageContext.fill(CGRect(x: 0, y: y, width: 300, height: 10))
}
for index in 0..<30 {
    let y = CGFloat(index * 65 + 12)
    pageContext.setFillColor(CGColor(srgbRed: 0.12, green: 0.12, blue: 0.12, alpha: 1))
    pageContext.fill(CGRect(x: CGFloat((index * 47) % 250), y: y,
                            width: CGFloat(30 + (index * 13) % 120), height: 4))
}
let page = pageContext.makeImage()!
var segments: [CGImage] = []
var strip: PixelRows?
var total = 0
var hash: UInt64?
var offset = 0
let viewport = 400, step = 260
var first = true
var detectedOverlaps: [Int] = []
while offset + viewport <= pageHeight {
    let frame = page.cropping(to: CGRect(x: 0, y: offset, width: pageWidth, height: viewport))!
    if first {
        segments.append(frame)
        total += viewport
        strip = PixelRows(image: frame)
        hash = PixelRows(image: frame)?.differenceHash()
        first = false
    } else if let result = ScrollingStitcher.append(frame: frame, segments: &segments, strip: &strip,
                                                    totalHeight: &total, maxHeight: 20000, lastHash: &hash) {
        detectedOverlaps.append(result.overlap)
    }
    offset += step
}
check(detectedOverlaps.first == 140, "the stitcher finds the 140 px overlap (got \(String(describing: detectedOverlaps.first)))")
check(total >= 1900, "the stitched image is taller than one viewport")
if let composed = ScrollingStitcher.compose(segments: segments, totalHeight: total, width: pageWidth) {
    check(composed.width == pageWidth && composed.height == total, "the composed image matches the agreed height")
    let pagePixel = sample(page, 150, 300)
    let outputPixel = sample(composed, 150, 300)
    let close = abs(pagePixel.0 - outputPixel.0) < 8 && abs(pagePixel.1 - outputPixel.1) < 8 && abs(pagePixel.2 - outputPixel.2) < 8
    check(close, "the stitched rows match the source")
}

// MARK: - Annotation rendering

let baseContext = CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
baseContext.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
baseContext.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
let base = baseContext.makeImage()!
let annotation = Annotation(tool: .rect, colorHex: "#E53935", size: 4,
                            points: [CGPoint(x: 20, y: 20), CGPoint(x: 120, y: 90)], fill: true)
let rendered = AnnotationRenderer.render(base: base, selectionSize: CGSize(width: 200, height: 200),
                                         annotations: [annotation], scale: 1)!
let inside = sample(rendered, 60, 50)
print("     inside:", inside)
check(inside.0 > 180 && inside.1 < 90 && inside.2 < 90, "the rectangle renderer draws the chosen color")
let outside = sample(rendered, 160, 160)
check(outside.0 > 240 && outside.1 > 240 && outside.2 > 240, "the renderer leaves the background intact")

print("")
if failures == 0 {
    print("All tests passed.")
} else {
    print("\(failures) test(s) failed.")
    exit(1)
}
