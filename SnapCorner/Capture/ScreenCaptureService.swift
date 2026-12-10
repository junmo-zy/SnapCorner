import AppKit
import ScreenCaptureKit
import CoreGraphics

enum CaptureError: LocalizedError {
    case noPermission
    case noDisplays
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noPermission: return "Screen Recording permission is required."
        case .noDisplays: return "No display could be captured."
        case .failed(let message): return message
        }
    }
}

final class ScreenCaptureService {
    static let shared = ScreenCaptureService()

    private func shareableContent() async throws -> SCShareableContent {
        try await SCShareableContent.current
    }

    private func screen(for display: SCDisplay) -> NSScreen? {
        NSScreen.screens.first { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number?.uint32Value == display.displayID
        }
    }

    private func ownApplication(in content: SCShareableContent) -> [SCRunningApplication] {
        content.applications.filter { $0.processID == getpid() }
    }

    private func ownWindows(in content: SCShareableContent) -> [SCWindow] {
        content.windows.filter { $0.owningApplication?.processID == getpid() }
    }

    private func filter(for display: SCDisplay, content: SCShareableContent) -> SCContentFilter {
        SCContentFilter(display: display,
                        excludingApplications: ownApplication(in: content),
                        exceptingWindows: ownWindows(in: content))
    }

    private func configuration(for filter: SCContentFilter, sourceRect: CGRect? = nil) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let size = sourceRect?.size ?? filter.contentRect.size
        let scale = CGFloat(filter.pointPixelScale)
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        if let sourceRect { config.sourceRect = sourceRect }
        config.captureResolution = .best
        config.showsCursor = false
        config.capturesAudio = false
        return config
    }

    func captureAllScreens() async throws -> [(NSScreen, CGImage)] {
        let content: SCShareableContent
        do {
            content = try await shareableContent()
        } catch {
            throw CaptureError.failed(error.localizedDescription)
        }
        guard !content.displays.isEmpty else { throw CaptureError.noDisplays }

        let captured = await withTaskGroup(of: (CGDirectDisplayID, CGImage)?.self) { group in
            for display in content.displays {
                let id = display.displayID
                let filter = filter(for: display, content: content)
                let config = configuration(for: filter)
                group.addTask {
                    do {
                        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                        return (id, image)
                    } catch {
                        NSLog("SnapCorner: display %u capture failed: %@", id, error.localizedDescription)
                        return nil
                    }
                }
            }
            var images: [CGDirectDisplayID: CGImage] = [:]
            for await result in group {
                if let (id, image) = result { images[id] = image }
            }
            return images
        }
        let results = content.displays.compactMap { display -> (NSScreen, CGImage)? in
            guard let image = captured[display.displayID], let screen = screen(for: display) else { return nil }
            return (screen, image)
        }
        if results.isEmpty { throw CaptureError.failed("The screen could not be captured.") }
        return results.sorted { $0.0.frame.minX < $1.0.frame.minX }
    }

    /// Capture one screen at its native resolution, optionally cropped to a rect in
    /// that screen's AppKit coordinates (bottom-left origin).
    func captureScreen(_ screen: NSScreen, rect: CGRect? = nil) async throws -> CGImage {
        let content: SCShareableContent
        do {
            content = try await shareableContent()
        } catch {
            throw CaptureError.failed(error.localizedDescription)
        }
        guard let display = content.displays.first(where: { display in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number?.uint32Value == display.displayID
        }) else { throw CaptureError.noDisplays }

        let filter = filter(for: display, content: content)
        let sourceRect = rect.flatMap { rect -> CGRect? in
            guard rect.width >= 1, rect.height >= 1 else { return nil }
            return CGRect(x: rect.minX, y: screen.frame.height - rect.maxY,
                          width: rect.width, height: rect.height)
        }
        do {
            return try await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: configuration(for: filter, sourceRect: sourceRect))
        } catch {
            guard let sourceRect else { throw CaptureError.failed(error.localizedDescription) }
            let full = try await captureScreen(screen)
            let pixelRect = sourceRect.applying(CGAffineTransform(
                scaleX: CGFloat(full.width) / screen.frame.width,
                y: CGFloat(full.height) / screen.frame.height)).integral
            guard let cropped = full.cropped(to: pixelRect) else {
                throw CaptureError.failed(error.localizedDescription)
            }
            return cropped
        }
    }

    /// Capture the frontmost window at its native size, without drawing our own UI.
    func captureActiveWindow() async throws -> (CGImage, NSRunningApplication?, CGFloat) {
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let ordered = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let content = try await shareableContent()
        let windows = content.windows.filter {
            $0.windowLayer == 0 && $0.frame.width > 1 && $0.frame.height > 1 &&
            $0.owningApplication?.processID != getpid()
        }
        let byID = Dictionary(uniqueKeysWithValues: windows.map { ($0.windowID, $0) })
        let visible = ordered.compactMap { info -> SCWindow? in
            guard let id = info[kCGWindowNumber as String] as? NSNumber else { return nil }
            return byID[id.uint32Value]
        }
        let target = visible.first { $0.owningApplication?.processID == frontPID } ?? visible.first
        guard let window = target, let pid = window.owningApplication?.processID else { throw CaptureError.noDisplays }
        let app = NSRunningApplication(processIdentifier: pid)
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = configuration(for: filter)
        configuration.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return (image, app, CGFloat(filter.pointPixelScale))
    }
}
