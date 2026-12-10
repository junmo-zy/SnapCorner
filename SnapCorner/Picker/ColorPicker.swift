import AppKit

@MainActor
final class ColorPickerController {
    static let shared = ColorPickerController()
    private var window: OverlayWindow?
    private var view: ColorPickerView?
    private var previousApp: NSRunningApplication?

    func start(config: Config) {
        guard window == nil else { return }
        guard Permissions.hasScreenRecording else {
            Permissions.requestScreenRecording()
            AppEnvironment.shared.showScreenPermissionAlert()
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        Task {
            do {
                let images = try await ScreenCaptureService.shared.captureAllScreens()
                await MainActor.run {
                    self.present(images: images, config: config)
                }
            } catch {
                await MainActor.run {
                    Toast.show(error.localizedDescription)
                }
            }
        }
    }

    private func present(images: [(NSScreen, CGImage)], config: Config) {
        let scene = CaptureScene(images: images)
        let window = OverlayWindow(contentRect: scene.union, styleMask: .borderless,
                                   backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let view = ColorPickerView(scene: scene, hex: config.colorHex, config: config)
        view.onClose = { [weak self] in self?.close() }
        window.contentView = view
        self.window = window
        self.view = view
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
    }

    func close() {
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        view = nil
        if let previousApp { previousApp.activate(options: [.activateIgnoringOtherApps]) }
    }
}

final class ColorPickerView: NSView {
    let scene: CaptureScene
    var hex: Bool
    let config: Config
    var onClose: (() -> Void)?
    private var point: CGPoint?
    private var tracking: NSTrackingArea?
    private var copied = false
    private var shiftHeld = false

    init(scene: CaptureScene, hex: Bool, config: Config) {
        self.scene = scene
        self.hex = hex
        self.config = config
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        NSColor.black.setFill()
        bounds.fill()
        for shot in scene.shots {
            context.saveGState()
            shot.image.drawFlipped(in: context, rect: shot.overlayRect)
            context.restoreGState()
        }
        guard let point, let shot = scene.shot(atOverlay: point) else {
            drawHint()
            return
        }
        let scale = shot.scale
        let pixelX = Int(((point.x - shot.overlayRect.minX) * scale).rounded(.down))
        let pixelY = Int(((point.y - shot.overlayRect.minY) * scale).rounded(.down))
        guard pixelX >= 0, pixelY >= 0, pixelX < shot.image.width, pixelY < shot.image.height else { return }
        let color = shot.image.pixelColor(at: CGPoint(x: pixelX, y: pixelY)) ?? .black
        drawMagnifier(at: point, pixelX: pixelX, pixelY: pixelY, color: color, context: context)
        if copied {
            let text = hex ? color.hexRGB : color.rgbText
            let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let string = NSAttributedString(string: text, attributes: attributes)
            let size = string.size()
            let rect = CGRect(x: point.x + 26, y: point.y - 34, width: size.width + 20, height: 26)
            NSColor.black.withAlphaComponent(0.8).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
            string.draw(at: CGPoint(x: rect.minX + 10, y: rect.minY + 5))
        }
    }

    private func drawHint() {
        let font = NSFont.systemFont(ofSize: 12)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let text = "\(LM.t("CLICK_TO_COPY", "Click to copy, Esc exits"))   \(hex ? "#RRGGBB" : "R, G, B")"
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        let rect = CGRect(x: 20, y: 20, width: size.width + 20, height: 28)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        string.draw(at: CGPoint(x: rect.minX + 10, y: rect.minY + 6))
    }

    private func drawMagnifier(at point: CGPoint, pixelX: Int, pixelY: Int, color: NSColor, context: CGContext) {
        let cols = 17, rows = 13
        let cell: CGFloat = 11
        let size = CGSize(width: CGFloat(cols) * cell, height: CGFloat(rows) * cell)
        var origin = CGPoint(x: point.x + 26, y: point.y + 26)
        if origin.x + size.width > scene.union.width - 8 { origin.x = point.x - size.width - 26 }
        if origin.y + size.height + 54 > scene.union.height - 8 { origin.y = point.y - size.height - 54 - 26 }
        origin.x = max(8, origin.x)
        origin.y = max(8, origin.y)
        guard let shot = scene.shot(atOverlay: point) else { return }
        let sourceX = clamp(pixelX - cols / 2, 0, max(0, shot.image.width - cols))
        let sourceY = clamp(pixelY - rows / 2, 0, max(0, shot.image.height - rows))
        let imageRect = CGRect(origin: origin, size: size)
        context.saveGState()
        context.setFillColor(NSColor.black.cgColor)
        context.fill(imageRect.insetBy(dx: -1, dy: -1))
        if let crop = shot.image.cropped(to: CGRect(x: sourceX, y: sourceY, width: cols, height: rows)) {
            context.interpolationQuality = .none
            crop.drawFlipped(in: context, rect: imageRect)
        }
        context.restoreGState()

        context.saveGState()
        context.setStrokeColor(Palette.accent.withAlphaComponent(0.28).cgColor)
        context.setLineWidth(0.5)
        for col in 0...cols {
            let x = origin.x + CGFloat(col) * cell
            context.move(to: CGPoint(x: x, y: origin.y))
            context.addLine(to: CGPoint(x: x, y: origin.y + size.height))
        }
        for row in 0...rows {
            let y = origin.y + CGFloat(row) * cell
            context.move(to: CGPoint(x: origin.x, y: y))
            context.addLine(to: CGPoint(x: origin.x + size.width, y: y))
        }
        context.strokePath()
        context.restoreGState()

        let centre = CGRect(x: origin.x + CGFloat(cols / 2) * cell,
                            y: origin.y + CGFloat(rows / 2) * cell,
                            width: cell, height: cell)
        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setLineWidth(1.5)
        context.stroke(centre)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
        context.setLineWidth(1)
        context.stroke(imageRect.insetBy(dx: 0.5, dy: 0.5))

        let panel = CGRect(x: origin.x, y: origin.y + size.height + 2, width: size.width, height: 50)
        context.setFillColor(NSColor.black.withAlphaComponent(0.82).cgColor)
        context.addPath(CGPath(roundedRect: panel, cornerWidth: 4, cornerHeight: 4, transform: nil))
        context.fillPath()
        let text = hex ? color.hexRGB : color.rgbText
        let font = NSFont.monospacedSystemFont(ofSize: 14, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        NSAttributedString(string: text, attributes: attributes)
            .draw(at: CGPoint(x: panel.minX + 9, y: panel.minY + 6))
        let smallFont = NSFont.systemFont(ofSize: 10)
        let hintAttributes: [NSAttributedString.Key: Any] = [
            .font: smallFont, .foregroundColor: NSColor.white.withAlphaComponent(0.7)
        ]
        let hint = "\(pixelX), \(pixelY)   \(LM.t("CLICK_TO_COPY", "Click to copy, Esc exits"))"
        NSAttributedString(string: hint, attributes: hintAttributes)
            .draw(at: CGPoint(x: panel.minX + 9, y: panel.minY + 28))
        let swatch = CGRect(x: panel.maxX - 24, y: panel.minY + 7, width: 15, height: 15)
        color.setFill()
        swatch.fill()
        NSColor.white.withAlphaComponent(0.4).setStroke()
        NSBezierPath(rect: swatch).stroke()
    }

    override func mouseMoved(with event: NSEvent) {
        point = convert(event.locationInWindow, from: nil)
        let shift = event.modifierFlags.contains(.shift)
        if shift != shiftHeld {
            shiftHeld = shift
            hex.toggle()
        }
        copied = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        self.point = point
        if event.modifierFlags.contains(.shift) { hex.toggle() }
        guard let color = scene.color(atOverlay: point) else { return }
        let text = hex ? color.hexRGB : color.rgbText
        NSPasteboard.general.writeText(text)
        copied = true
        needsDisplay = true
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    override func rightMouseDown(with event: NSEvent) {
        onClose?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onClose?()
        } else if event.charactersIgnoringModifiers?.lowercased() == "c" {
            if let point, let color = scene.color(atOverlay: point) {
                NSPasteboard.general.writeText(hex ? color.hexRGB : color.rgbText)
                copied = true
                needsDisplay = true
            }
        } else if event.keyCode == 56 || event.keyCode == 60 {
            hex.toggle()
            needsDisplay = true
        } else {
            super.keyDown(with: event)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        if shift != shiftHeld {
            shiftHeld = shift
            hex.toggle()
            needsDisplay = true
        }
    }
}
