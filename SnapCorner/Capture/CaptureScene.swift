import AppKit
import CoreGraphics

struct ScreenShot {
    let screen: NSScreen
    let image: CGImage
    let frame: CGRect
    let overlayRect: CGRect
    let scale: CGFloat
}

final class CaptureScene {
    let union: CGRect
    let shots: [ScreenShot]
    private let primaryHeight: CGFloat

    init(shots: [ScreenShot], union: CGRect) {
        self.shots = shots
        self.union = union
        self.primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
    }

    convenience init(images: [(NSScreen, CGImage)]) {
        let union = WindowGeometry.unionFrame()
        let shots = images.map { screen, image -> ScreenShot in
            ScreenShot(screen: screen, image: image, frame: screen.frame,
                       overlayRect: WindowGeometry.overlayRect(for: screen, union: union),
                       scale: CGFloat(image.width) / max(1, screen.frame.width))
        }
        self.init(shots: shots, union: union)
    }

    private func displayUUID(_ shot: ScreenShot) -> String? {
        guard let id = shot.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    func savedRegion(_ rect: CGRect) -> [SavedDisplayRegion] {
        shots.compactMap { shot in
            guard !shot.overlayRect.intersection(rect).isEmpty, let id = displayUUID(shot) else { return nil }
            return SavedDisplayRegion(displayUUID: id, localRect: rect.offsetBy(dx: -shot.overlayRect.minX, dy: -shot.overlayRect.minY))
        }
    }

    func restoredRegion(_ regions: [SavedDisplayRegion]) -> CGRect? {
        var result: CGRect?
        for region in regions {
            guard let shot = shots.first(where: { displayUUID($0) == region.displayUUID }) else { return nil }
            let rect = region.localRect.offsetBy(dx: shot.overlayRect.minX, dy: shot.overlayRect.minY)
            guard result == nil || rect == result else { return nil }
            result = rect
        }
        guard let rect = result, CGRect(origin: .zero, size: union.size).contains(rect),
              Set(savedRegion(rect).map(\.displayUUID)) == Set(regions.map(\.displayUUID)),
              regions.count != 1 || shots.contains(where: { $0.overlayRect.contains(rect) }) else { return nil }
        return rect
    }

    func shot(atOverlay point: CGPoint) -> ScreenShot? {
        shots.first { $0.overlayRect.contains(point) }
    }

    func shot(forOverlay rect: CGRect) -> ScreenShot? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return shot(atOverlay: center)
            ?? shots.max { lhs, rhs in lhs.overlayRect.intersection(rect).area < rhs.overlayRect.intersection(rect).area }
    }

    func scale(atOverlay point: CGPoint) -> CGFloat {
        shot(atOverlay: point)?.scale ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    func scale(forOverlay rect: CGRect) -> CGFloat {
        // A selection spanning 1× and 2× displays must retain the finer pixels.
        shots.lazy.filter { !$0.overlayRect.intersection(rect).isEmpty }.map(\.scale).max() ?? 1
    }

    func globalRect(fromOverlay rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + union.minX,
               y: union.maxY - rect.maxY,
               width: rect.width, height: rect.height)
    }

    func overlayRect(fromGlobal rect: CGRect) -> CGRect {
        CGRect(x: rect.minX - union.minX,
               y: union.maxY - rect.maxY,
               width: rect.width, height: rect.height)
    }

    /// Convert a CGWindowList rect (top-left, primary display origin) to overlay coordinates.
    func overlayRect(fromWindowList rect: CGRect) -> CGRect {
        let top = primaryHeight - union.maxY
        return CGRect(x: rect.minX - union.minX, y: rect.minY - top, width: rect.width, height: rect.height)
    }

    /// The inverse of overlayRect(fromWindowList:), for CGEvent locations.
    func windowListPoint(fromOverlay point: CGPoint) -> CGPoint {
        let top = primaryHeight - union.maxY
        return CGPoint(x: point.x + union.minX, y: point.y + top)
    }

    func color(atOverlay point: CGPoint) -> NSColor? {
        guard let shot = shot(atOverlay: point) else { return nil }
        let localX = (point.x - shot.overlayRect.minX) * shot.scale
        let localY = (point.y - shot.overlayRect.minY) * shot.scale
        return shot.image.pixelColor(at: CGPoint(x: localX.rounded(.down), y: localY.rounded(.down)))
    }

    func crop(overlayRect rect: CGRect, scale outputScale: CGFloat? = nil) -> CGImage? {
        let clipped = rect.intersection(CGRect(origin: .zero, size: union.size))
        guard clipped.width >= 1, clipped.height >= 1 else { return nil }
        let targetScale = outputScale ?? scale(forOverlay: clipped)
        let pixelWidth = max(1, Int((clipped.width * targetScale).rounded()))
        let pixelHeight = max(1, Int((clipped.height * targetScale).rounded()))
        guard let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: 1, y: -1)
        for shot in shots {
            let intersection = shot.overlayRect.intersection(clipped)
            if intersection.isEmpty { continue }
            let sourceRect = CGRect(
                x: (intersection.minX - shot.overlayRect.minX) * shot.scale,
                y: (intersection.minY - shot.overlayRect.minY) * shot.scale,
                width: intersection.width * shot.scale,
                height: intersection.height * shot.scale
            )
            guard let piece = shot.image.cropped(to: sourceRect) else { continue }
            let destination = CGRect(
                x: (intersection.minX - clipped.minX) * targetScale,
                y: (intersection.minY - clipped.minY) * targetScale,
                width: intersection.width * targetScale,
                height: intersection.height * targetScale
            )
            piece.drawFlipped(in: context, rect: destination)
        }
        return context.makeImage()
    }

    /// Crop exactly what a selection contains, at the display's native resolution.
    func cropNative(_ rect: CGRect) -> (image: CGImage, scale: CGFloat)? {
        let scale = scale(forOverlay: rect)
        if let shot = shot(forOverlay: rect), shot.overlayRect.contains(rect) {
            let pixels = CGRect(x: (rect.minX - shot.overlayRect.minX) * scale,
                                y: (rect.minY - shot.overlayRect.minY) * scale,
                                width: rect.width * scale, height: rect.height * scale)
            if pixels == pixels.integral, let image = shot.image.cropped(to: pixels) { return (image, scale) }
        }
        guard let image = crop(overlayRect: rect, scale: scale) else { return nil }
        return (image, scale)
    }
}

private extension CGRect {
    var area: CGFloat { width * height }
}

struct DetectedRegion {
    let rect: CGRect          // overlay coordinates
    let title: String
    let appName: String
    let windowID: CGWindowID?
    let isElement: Bool
    let axElement: AXUIElement?

    var displayTitle: String {
        if !title.isEmpty { return title }
        return appName
    }
}

final class WindowDetector {
    private var windowRegions: [DetectedRegion]?
    private var cycleIndex = 0
    private var cycleKey: String = ""

    func resetCycle() {
        cycleIndex = 0
        cycleKey = ""
    }

    func regions(at point: CGPoint, scene: CaptureScene, detect: String, ownPID: pid_t) -> [DetectedRegion] {
        var regions: [DetectedRegion] = []

        if detect == "elements", Permissions.hasAccessibility {
            regions.append(contentsOf: accessibilityRegions(at: scene.windowListPoint(fromOverlay: point), scene: scene))
        }

        if windowRegions == nil {
            windowRegions = frozenWindowRegions(scene: scene, ownPID: ownPID)
        }
        regions.append(contentsOf: (windowRegions ?? []).filter { $0.rect.contains(point) })

        // Prefer the smallest region under the pointer: a panel inside a window wins.
        regions.sort { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
        return regions
    }

    // The screen pixels and window geometry belong to the same frozen capture session.
    private func frozenWindowRegions(scene: CaptureScene, ownPID: pid_t) -> [DetectedRegion] {
        var regions: [DetectedRegion] = []
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        if let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
            for info in list {
                guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID else { continue }
                let layer = info[kCGWindowLayer as String] as? Int ?? 0
                guard layer == 0 else { continue }
                let alpha = info[kCGWindowAlpha as String] as? Double ?? 1
                guard alpha > 0.01 else { continue }
                guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                      let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
                if bounds.width < 8 || bounds.height < 8 { continue }
                let overlay = scene.overlayRect(fromWindowList: bounds)
                let owner = info[kCGWindowOwnerName as String] as? String ?? ""
                if owner == "Window Server" || owner == "Dock" { continue }
                let title = info[kCGWindowName as String] as? String ?? ""
                let windowID = info[kCGWindowNumber as String] as? CGWindowID
                regions.append(DetectedRegion(rect: overlay, title: title, appName: owner,
                                              windowID: windowID, isElement: false, axElement: nil))
            }
        }

        return regions
    }

    /// Walk the pointer through the candidates when the wheel turns.
    func cycled(_ regions: [DetectedRegion], at point: CGPoint, step: Int) -> DetectedRegion? {
        guard !regions.isEmpty else { return nil }
        let key = "\(Int(point.x / 4)),\(Int(point.y / 4)),\(regions.count)"
        if key != cycleKey {
            cycleKey = key
            cycleIndex = 0
        } else {
            cycleIndex = (cycleIndex + step) % regions.count
            if cycleIndex < 0 { cycleIndex += regions.count }
        }
        return regions[cycleIndex % regions.count]
    }

    private func accessibilityRegions(at point: CGPoint, scene: CaptureScene) -> [DetectedRegion] {
        let system = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element)
        guard result == .success, var current = element else { return [] }
        var regions: [DetectedRegion] = []
        for depth in 0..<3 {
            if let rect = frame(of: current) {
                let overlay = scene.overlayRect(fromWindowList: rect)
                if overlay.width >= 4, overlay.height >= 4 {
                    let title = attribute(current, kAXTitleAttribute) as? String
                        ?? attribute(current, kAXDescriptionAttribute) as? String ?? ""
                    let app = attribute(current, kAXRoleDescriptionAttribute) as? String ?? ""
                    regions.append(DetectedRegion(rect: overlay, title: title, appName: app,
                                                  windowID: nil, isElement: true, axElement: current))
                }
            }
            guard let rawParent = attribute(current, kAXParentAttribute),
                  CFGetTypeID(rawParent) == AXUIElementGetTypeID() else { break }
            current = rawParent as! AXUIElement
            _ = depth
        }
        return regions
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        var position = CGPoint.zero
        var size = CGSize.zero
        guard let rawPosition = attribute(element, kAXPositionAttribute),
              let rawSize = attribute(element, kAXSizeAttribute),
              CFGetTypeID(rawPosition) == AXValueGetTypeID(),
              CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
        let positionValue = rawPosition as! AXValue
        let sizeValue = rawSize as! AXValue
        guard AXValueGetValue(positionValue, .cgPoint, &position),
              AXValueGetValue(sizeValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return result == .success ? value : nil
    }
}
