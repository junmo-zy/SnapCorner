import AppKit
import AVFoundation
import CoreGraphics
import CoreText

enum Permissions {
    static var hasScreenRecording: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    static var hasAccessibility: Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static var hasMicrophone: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    static func requestMicrophone(completion: @escaping (Bool) -> Void = { _ in }) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    static func openScreenRecordingSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }

    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}

extension CGImage {
    var size: CGSize { CGSize(width: width, height: height) }

    func cropped(to rect: CGRect) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let clipped = rect.intersection(bounds).integral
        guard !clipped.isEmpty else { return nil }
        return cropping(to: clipped)
    }

    func scaled(to size: CGSize, smooth: Bool = true) -> CGImage? {
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = smooth ? .high : .none
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    func pixelColor(at point: CGPoint) -> NSColor? {
        let x = Int(point.x), y = Int(point.y)
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        guard let one = cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return NSColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                       blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }

    func pngData() -> Data? {
        let rep = NSBitmapImageRep(cgImage: self)
        return rep.representation(using: .png, properties: [:])
    }

    func jpegData(quality: CGFloat = 0.9) -> Data? {
        let rep = NSBitmapImageRep(cgImage: self)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    var nsImage: NSImage {
        NSImage(cgImage: self, size: NSSize(width: width, height: height))
    }

    func drawFlipped(in context: CGContext, rect: CGRect) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(self, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        context.restoreGState()
    }
}

extension NSImage {
    var cgImageRepresentation: CGImage? {
        var rect = CGRect(origin: .zero, size: size)
        return cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    func pngData() -> Data? {
        guard let cg = cgImageRepresentation else { return nil }
        return cg.pngData()
    }
}

extension NSPasteboard {
    func writeImage(_ image: CGImage) {
        clearContents()
        var types: [NSPasteboard.PasteboardType] = [.tiff]
        let png = image.pngData()
        if png != nil { types.insert(.png, at: 0) }
        declareTypes(types, owner: nil)
        if let png { setData(png, forType: .png) }
        if let tiff = image.nsImage.tiffRepresentation { setData(tiff, forType: .tiff) }
    }

    func writeText(_ text: String) {
        clearContents()
        setString(text, forType: .string)
    }

    var image: CGImage? {
        if let data = data(forType: .png), let rep = NSBitmapImageRep(data: data) {
            return rep.cgImage
        }
        if let types = pasteboardItems?.compactMap({ $0.types }).flatMap({ $0 }) {
            for type in types where type == .tiff {
                if let data = data(forType: type), let rep = NSBitmapImageRep(data: data) {
                    return rep.cgImage
                }
            }
        }
        if let image = readObjects(forClasses: [NSImage.self], options: nil)?.first as? NSImage {
            return image.cgImageRepresentation
        }
        return nil
    }

    var text: String? {
        string(forType: .string)
    }
}

enum FileExport {
    static func desktopURL() -> URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
    }

    static func ensureDirectory(_ path: String) -> URL? {
        guard !path.isEmpty else { return desktopURL() }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            return isDir.boolValue ? url : nil
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        } catch {
            return nil
        }
    }

    @discardableResult
    static func savePNG(_ image: CGImage, to directory: URL, name: String) -> URL? {
        let url = uniqueURL(directory.appendingPathComponent(name).appendingPathExtension("png"))
        guard let data = image.pngData() else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            NSLog("SnapCorner: could not write %@: %@", url.path, error.localizedDescription)
            return nil
        }
    }

    static func uniqueURL(_ url: URL) -> URL {
        var candidate = url
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let base = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension
            candidate = url.deletingLastPathComponent()
                .appendingPathComponent("\(base) \(counter)")
                .appendingPathExtension(ext)
            counter += 1
        }
        return candidate
    }
}

enum WindowGeometry {
    static func unionFrame() -> CGRect {
        NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
    }

    static func overlayRect(for screen: NSScreen, union: CGRect) -> CGRect {
        CGRect(x: screen.frame.minX - union.minX,
               y: union.maxY - screen.frame.maxY,
               width: screen.frame.width,
               height: screen.frame.height)
    }

    static func flippedPoint(_ point: CGPoint, union: CGRect) -> CGPoint {
        CGPoint(x: point.x, y: union.maxY - point.y)
    }

    static func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    }
}

extension CGRect {
    var integralPoints: CGRect {
        CGRect(x: min(origin.x, origin.x + width).rounded(.down),
               y: min(origin.y, origin.y + height).rounded(.down),
               width: abs(width).rounded(.up),
               height: abs(height).rounded(.up))
    }

    func normalized() -> CGRect {
        CGRect(x: min(minX, maxX), y: min(minY, maxY), width: abs(width), height: abs(height))
    }
}

func clamp<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T {
    min(max(value, low), high)
}

func formatPixels(_ value: CGFloat) -> String {
    String(Int(value.rounded()))
}
